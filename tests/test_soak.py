"""Campaign soak: A hosts a cheat-start campaign, B joins as guest 1, and they play missions in a row.

Each mission: the host runs the Geoscape for three days (popups clicked away), launches the first mission the
Skyranger flies to (a Guerrilla Op is spawned when the Geoscape offers none) with a squad of four, two soldiers
per player, and waits until the guest watches it. Both play two rounds (host group, guest group, aliens); then
the host completes every objective and wins (@winmission: story missions go away once won, so the campaign
moves on), clicks through the mission end and waits until the guest is back on the Avenger. A fingerprint
barrier that survives the guest's reconnects (@syncfp / @waitsynced) ends each mission.

The host's first mission end plays a 98 s movie that blocks its game; the host announces it (CoopHeartbeat), and the
guest's connection outlasts it (InitialConnectTimeout 360 s in the mod's XComEngine.ini). The guest comes back from each mission through the main
menu, so the guest-side waits are the ones that run again after a map change.
Only test_soak40 and test_soak40_solo keep the game's cutscenes, as a real campaign plays them; test_soak4 skips them
(coopkit's default), that movie among them.

test_soak40 runs for hours: it is deselected by default (pyproject: -m "not long"); run it with -m long.
test_soak40_solo plays test_soak40's missions on the host alone, as single player, for as long; it is a reference
run (-m reference), selected by its node id.
test_soak2_heap plays two missions with the double-free detector (Scenario.heap_check) in both copies, and checks that
it loaded. test_soak40 and test_soak40_solo run without it, on the game's own allocator path.

The host saves at the end. A run that passed keeps that save as fixture soak<N> (coopkit.fixtures; a newer run
replaces it), and test_fixture_join[soak<N>] starts from it: the host loads it, a new guest joins, one more mission.
"""
import re
from dataclasses import replace

import pytest

from coopkit import fixtures
from coopkit.runner import RunResult, Scenario, events
from tests.test_strategy import GUEST, HOST

ROUNDS = 2
GEOSCAPE_HOURS = 72
MISSION_SECONDS = 900
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
MISSION_MARK = re.compile(r"CoopContent: mark soak mission (\d+)")
# the host's mark at the start of each mission and the guest's when it is back on the Avenger, with the log's seconds
MEMORY_MARK = re.compile(r"\[(\d+\.\d+)\] CoopContent: mark soak (?:mission|back) (\d+)")
# the host's steps that need a co-op session: soldier owners, the guest's map loads, the fingerprint barrier
COOP_ONLY = ("@tagsquad", "@markloaded", "@waitloadedsince", "@syncfp")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
# the smallest whole-history send that never arrived before CoopHistoryPacer (upstream run soakstory16)
OLD_LIMIT_KB = 685.36
TRANSFER_DONE = "CoopHandoff: history transfer done:"
TRANSFER_DROPPED = "CoopHandoff: history transfer dropped"
CONNECTION_CLOSED = "NetComeGo: Close IpNet"
# the first line of each report of the heap check (tools\coophook)
DOUBLE_FREE = re.compile(r"^(?:double free|realloc of a freed block) .*", re.M)
# the harness's line when a group of this copy's has begun its turn (@waitturn), with its ending when the game passed
# over the group (none of its soldiers could act)
GROUP_TURN = re.compile(r"CoopHarness: waitturn: this copy's group began its turn in XCom turn (\d+)"
                        r"(; the game has ended it)?")


def completed_sends(log: str) -> list[float]:
    """The whole-history sends (kb) in one process's log that reached a guest: the next pacer transfer after the send
    logged "done", with no dropped transfer, closed connection or newer whole send in between. A send without a
    connection (growhistory measures the history with one) gets no transfer, so it never counts."""
    done: list[float] = []
    pending: float | None = None
    for line in log.splitlines():
        if m := HISTORY_SENT.search(line):
            pending = float(m.group(1))
        elif TRANSFER_DONE in line:
            if pending is not None:
                done.append(pending)
            pending = None
        elif TRANSFER_DROPPED in line or CONNECTION_CLOSED in line:
            pending = None
    return done


def mission_steps(n: int) -> tuple[list[str], list[str]]:
    """The host's and the guest's steps for soak mission n, from the Avenger back to the Avenger. Each copy waits for
    its turn of each round by the XCom turn number (@waitturn, as tests.test_endgame.mission_rounds): the game passes
    over a group none of whose soldiers can act, and both copies count that turn too. The host's last wait is for a
    turn it can play; the guest ends every turn it gets after its rounds until the mission ends (@passturns)."""
    # @markloaded right after the mission map loads: the server is closed for the mission build then, so the
    # next guest map load is the mission it watches
    host = [f"1|@mark soak mission {n}", f"1|@geotime {GEOSCAPE_HOURS}", "1|@hud", "2|@soakmission",
            "1|@squad 4", "1|@tagsquad", "2|@launch", "1|@waittactical", "1|@markloaded", "1|@missionstart",
            "1|@waitmyturn", "1|@waitloadedsince 1"]
    host += [step for turn in range(2, ROUNDS + 1) for step in ("2|@endturn", f"1|@waitturn {turn}")]
    host += ["2|@endturn", "1|@waitmyturn"]
    host += ["1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss",
             "1|@syncfp", "1|@histinfo"]
    guest = ["1|@waittactical"] + [step for turn in range(1, ROUNDS + 1)
                                   for step in (f"1|@waitturn {turn}", "2|@endturn")]
    guest += ["1|@passturns", "1|@waitstrategy", "1|@waitsynced", f"1|@mark soak back {n}", "1|@histinfo"]
    return host, guest


def mission_turns(log: str) -> list[list[tuple[int, bool]]]:
    """The turns a copy's @waitturn steps saw, by soak mission: its log split at its "mark soak back" lines (the last
    list holds the turns after the last mark; a log without one is a single list): (XCom turn, played), played false
    for a turn the game passed over."""
    return [[(int(turn), not passed) for turn, passed in GROUP_TURN.findall(part)]
            for part in re.split(r"CoopContent: mark soak back \d+", log)]


def soak_scenario(missions: int, cutscenes: bool, solo: bool = False) -> Scenario:
    """solo: the host's missions alone, as single player with the mod loaded (no co-op session, no guest)."""
    host, guest = (["2|@newcampaign", "1|@waitstrategy"], []) if solo else (list(HOST), list(GUEST))
    for n in range(1, missions + 1):
        host_steps, guest_steps = mission_steps(n)
        host += [s for s in host_steps if not (solo and s.split("|")[1].split(" ")[0] in COOP_ONLY)]
        guest += guest_steps
    copies = {"A": host + ["1|@save"]} if solo else {"A": host + ["1|@save"], "B": guest}
    return Scenario(copies, timeout=600 + missions * MISSION_SECONDS, cutscenes=cutscenes)


def history_sizes(host_log: str) -> dict[int, list[tuple[float, int]]]:
    """The host's whole-history sends (kb, states) by mission; 0 is the guest's join before mission 1."""
    sizes: dict[int, list[tuple[float, int]]] = {0: []}
    mission = 0
    for line in host_log.splitlines():
        if m := MISSION_MARK.search(line):
            mission = int(m.group(1))
            sizes[mission] = []
        elif m := HISTORY_SENT.search(line):
            sizes[mission].append((float(m.group(1)), int(m.group(2))))
    return sizes


def report_sizes(result: RunResult, host_log: str) -> dict[int, list[tuple[float, int]]]:
    """history_sizes, written to history-sizes.txt in the run's folder and printed."""
    sizes = history_sizes(host_log)
    report = "\n".join(f"mission {n}: " + ", ".join(f"{kb} kb ({states} states)" for kb, states in sends)
                       for n, sends in sizes.items())
    (result.outdir / "history-sizes.txt").write_text(report + "\n", encoding="utf-8")
    print(f"\n{result.outdir}\nmissions won: {[m for m, _ in WON.findall(host_log)]}\nhost history sends:\n{report}")
    return sizes


def check_missions(result: RunResult, host_log: str, missions: int, barriers: int) -> None:
    """Every mission: the host won it with its objectives done, the guest (B) began its turn in each of the mission's
    rounds and played at least one of them, and came back, and both copies had the same campaign at each fingerprint
    barrier (one per mission, `barriers` in all)."""
    won = WON.findall(host_log)
    assert [done for _, done in won] == ["true"] * missions, f"{result.outdir}: won {won}"
    turns = mission_turns(result.logs["B"])[:missions]
    assert [len(t) for t in turns] == [ROUNDS] * missions and all(any(p for _, p in t) for t in turns), \
        f"{result.outdir}: the guest's turns by mission (XCom turn, played): {turns}"
    backs = [int(n) for n in re.findall(r"CoopContent: mark soak back (\d+)", result.logs["B"])]
    assert backs == list(range(1, missions + 1)), f"{result.outdir}: guest back from missions {backs}"
    host_fps = [e["fp"] for e in events(host_log) if e["event"] == "hist"]
    guest_fps = [e["fp"] for e in result.events("B", "hist")]
    assert len(host_fps) == barriers and host_fps == guest_fps, \
        f"{result.outdir}: fingerprints by barrier\n  A {host_fps}\n  B {guest_fps}"


def report_memory(result: RunResult) -> None:
    """Each copy's private bytes and handle count at each of its soak marks (the first sample of the runner's
    memory.csv at or after the mark), written to memory-by-mission.txt in the run's folder and printed: a leak shows
    as growth from mission to mission."""
    samples: dict[str, list[tuple[int, str, str]]] = {}
    for line in (result.outdir / "memory.csv").read_text(encoding="utf-8").splitlines()[1:]:
        key, seconds, _, private, handles = line.split(",")
        samples.setdefault(key, []).append((int(seconds), private, handles))
    lines = []
    for key, text in result.logs.items():
        for at, n in MEMORY_MARK.findall(text):
            after = [s for s in samples.get(key, []) if s[0] >= float(at)]
            if after:
                lines.append(f"{key} mark {n} at {at} s: private {after[0][1]} MB, handles {after[0][2]}")
    (result.outdir / "memory-by-mission.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


def play_soak(play, missions: int, past_old_limit: bool = False, cutscenes: bool = False,
              heap_check: bool = True) -> None:
    result = play(replace(soak_scenario(missions, cutscenes), heap_check=heap_check))
    report_sizes(result, result.logs["A"])
    report_memory(result)
    result.check({
        "A": ["host: guests back [1] of [1] : sending the campaign"],
        "B": ["guest: reconnected, given player 1"],
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]},
       match={"A": [r"save done slot=\d+ ok=true"]})
    check_missions(result, result.logs["A"], missions, missions)
    if past_old_limit:
        # the campaign got big enough that a whole send arrived that the engine alone loses
        largest = max(completed_sends(result.logs["A"]), default=0.0)
        assert largest >= OLD_LIMIT_KB, \
            f"{result.outdir}: largest completed whole send {largest} kb, below {OLD_LIMIT_KB} kb"
    sent = HISTORY_SENT.findall(result.logs["A"])
    folder = fixtures.store(result, "A", f"soak{missions}",
                            {"missions": missions, "history_kb": float(sent[-1][0]) if sent else None})
    print(f"fixture soak{missions}: {folder}")


def test_soak4(play):
    play_soak(play, 4)


def test_soak2_heap(play):
    # Two missions with the double-free detector in both copies (Scenario.heap_check): no block is freed twice. Each
    # mission opens a connection per guest and closes it; every connection's mirror event manager shares the critical
    # section of Default__X2EventManager, and each mirror the game collects frees it (CoopMirrorKeeper).
    result = play(replace(soak_scenario(2, cutscenes=False), heap_check=True))
    result.check()
    loaded = {tag: "coophook loaded" in text for tag, text in result.heap.items()}
    assert loaded == {"A": True, "B": True}, f"{result.outdir}: heap check loaded {loaded}"
    reports = {tag: DOUBLE_FREE.findall(text) for tag, text in result.heap.items()}
    assert reports == {"A": [], "B": []}, f"{result.outdir}: {reports}"


@pytest.mark.long
def test_soak40(play):
    # about a whole campaign's worth of missions, with the history the game itself grows
    play_soak(play, 40, past_old_limit=True, cutscenes=True, heap_check=False)


@pytest.mark.reference
def test_soak40_solo(play):
    # the single-player reference for test_soak40: its missions with no guest and no co-op session
    result = play(replace(soak_scenario(40, cutscenes=True, solo=True), heap_check=False))
    report_memory(result)
    result.check(forbid={"A": ["launch: no available mission", "winmission failed"]},
                 match={"A": [r"save done slot=\d+ ok=true"]})
    won = WON.findall(result.logs["A"])
    assert [done for _, done in won] == ["true"] * 40, f"{result.outdir}: won {won}"


# grown12mb-m4: test_lategame_soak's save after its fourth mission (@growhistory 12288, then 4 missions; 20261128-090501)
# soak16: frozen, since no test makes it any more. It is the save of play_soak(play, 16, past_old_limit=True,
# cutscenes=True) after 16 missions with the cutscenes (run 20261129-070343-test_soak16, commit 987f429). To make it
# again, run that call in a test of its own; after a fingerprint format change, run
# `uv run python -m coopkit.fixtures refresh soak16`.
@pytest.mark.parametrize("name", ["soak4", "soak16", "soak40", "grown12mb-m4"])
def test_fixture_join(play, name):
    # The host loads a campaign a soak run kept (coopkit.fixtures) and hosts it again by itself (bAutoHostOnLoad); a
    # guest that never held it joins and gets the whole history, and both play one more mission.
    info = fixtures.load(name)
    if info is None:
        pytest.skip(f"no fixture {name} in {fixtures.root()}: test_soak4 and test_soak40 keep theirs when they pass; "
                    "the comment above this test says how the others are made")
    if info.get("fp_format") != fixtures.fp_format():
        pytest.fail(f"fixture {name} has an old fingerprint; run `uv run python -m coopkit.fixtures refresh {name}`")
    n = info["missions"] + 1
    host_steps, guest_steps = mission_steps(n)
    result = play(Scenario({
        "A": ["1|@port {port}", "2|@loadfile {fixture}", "1|@waitstrategy", "1|@histinfo", "1|@waitguests 1"] + host_steps,
        "B": GUEST + guest_steps,
    }, fixtures={"A": name}, start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")},
        timeout=600 + MISSION_SECONDS))
    host_fps = [e["fp"] for e in result.events("A", "hist")]
    guest_fps = [e["fp"] for e in result.events("B", "hist")]
    won = WON.findall(result.logs["A"])
    also = [] if host_fps[:1] == [info["fp"]] else \
        [f"A: the campaign loaded is not fixture {name} (fp {info['fp']}); first fingerprint after the load: {host_fps[:1]}"]
    if host_fps[1:] != guest_fps or len(guest_fps) != 1:
        also.append(f"fingerprints at the mission's end: A {host_fps[1:]}, B {guest_fps}")
    if [done for _, done in won] != ["true"]:
        also.append(f"A: won {won}")
    result.check({
        "A": ["load read ok=true", "host: co-op campaign loaded on the Avenger: hosting again",
              "mods match: sending the campaign history", f"CoopContent: mark soak mission {n}"],
        "B": ["entering Avenger as mirror", f"CoopContent: mark soak back {n}"],
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]}, also=also)
