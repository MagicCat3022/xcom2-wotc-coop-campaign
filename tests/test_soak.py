"""Campaign soak: A hosts a cheat-start campaign, B joins as guest 1, and they play missions in a row.

Each mission: the host runs the Geoscape for three days (popups clicked away), launches the first mission the
Skyranger flies to (a Guerrilla Op is spawned when the Geoscape offers none) with a squad of four, two soldiers
per player, and waits until the guest watches it. Both play two rounds (host group, guest group, aliens); then
the host completes every objective and wins (@winmission: story missions go away once won, so the campaign
moves on), clicks through the mission end and waits until the guest is back on the Avenger. A fingerprint
barrier that survives the guest's reconnects (@syncfp / @waitsynced) ends each mission.

The host's first mission end plays a 98 s movie that blocks its game; the guest's connection outlasts it
(InitialConnectTimeout 180 s in the mod's XComEngine.ini). The guest comes back from each mission through the main
menu, so the guest-side waits are the ones that run again after a map change.
Only test_soak40 keeps the game's cutscenes, as a real campaign plays them; test_soak4 skips them (coopkit's default),
that movie among them.

test_soak40 runs for hours: it is deselected by default (pyproject: -m "not long"); run it with -m long.

The host saves at the end. A run that passed keeps that save as fixture soak<N> (coopkit.fixtures; a newer run
replaces it), and test_fixture_join[soak<N>] starts from it: the host loads it, a new guest joins, one more mission.
"""
import re

import pytest

from coopkit import fixtures
from coopkit.runner import RunResult, Scenario, events
from tests.test_strategy import GUEST, HOST

ROUNDS = 2
GEOSCAPE_HOURS = 72
MISSION_SECONDS = 900
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
MISSION_MARK = re.compile(r"CoopContent: mark soak mission (\d+)")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
# the smallest whole-history send that never arrived before CoopHistoryPacer (upstream run soakstory16)
OLD_LIMIT_KB = 685.36
TRANSFER_DONE = "CoopHandoff: history transfer done:"
TRANSFER_DROPPED = "CoopHandoff: history transfer dropped"
CONNECTION_CLOSED = "NetComeGo: Close IpNet"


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
    """The host's and the guest's steps for soak mission n, from the Avenger back to the Avenger."""
    # @markloaded right after the mission map loads: the server is closed for the mission build then, so the
    # next guest map load is the mission it watches
    host = [f"1|@mark soak mission {n}", f"1|@geotime {GEOSCAPE_HOURS}", "1|@hud", "2|@soakmission",
            "1|@squad 4", "1|@tagsquad", "2|@launch", "1|@waittactical", "1|@markloaded", "1|@missionstart",
            "1|@waitmyturn", "1|@waitloadedsince 1"]
    host += ["2|@endturn", "1|@waitmyturn"] * ROUNDS
    host += ["1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss",
             "1|@syncfp", "1|@histinfo"]
    guest = ["1|@waittactical"] + ["1|@waitmyturn", "2|@endturn"] * ROUNDS
    guest += ["1|@waitstrategy", "1|@waitsynced", f"1|@mark soak back {n}", "1|@histinfo"]
    return host, guest


def soak_scenario(missions: int, cutscenes: bool) -> Scenario:
    host, guest = list(HOST), list(GUEST)
    for n in range(1, missions + 1):
        host_steps, guest_steps = mission_steps(n)
        host += host_steps
        guest += guest_steps
    return Scenario({"A": host + ["1|@save"], "B": guest}, timeout=600 + missions * MISSION_SECONDS,
                    cutscenes=cutscenes)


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
    """Every mission: the host won it with its objectives done, the guest (B) played its turns and came back, and
    both copies had the same campaign at each fingerprint barrier (one per mission, `barriers` in all)."""
    won = WON.findall(host_log)
    assert [done for _, done in won] == ["true"] * missions, f"{result.outdir}: won {won}"
    guest_turns = [e for e in result.events("B", "step") if e["cmd"] == "@endturn"]
    assert len(guest_turns) == missions * ROUNDS, f"{result.outdir}: guest ended {len(guest_turns)} turns"
    backs = [int(n) for n in re.findall(r"CoopContent: mark soak back (\d+)", result.logs["B"])]
    assert backs == list(range(1, missions + 1)), f"{result.outdir}: guest back from missions {backs}"
    host_fps = [e["fp"] for e in events(host_log) if e["event"] == "hist"]
    guest_fps = [e["fp"] for e in result.events("B", "hist")]
    assert len(host_fps) == barriers and host_fps == guest_fps, \
        f"{result.outdir}: fingerprints by barrier\n  A {host_fps}\n  B {guest_fps}"


def play_soak(play, missions: int, past_old_limit: bool = False, cutscenes: bool = False) -> None:
    result = play(soak_scenario(missions, cutscenes))
    report_sizes(result, result.logs["A"])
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


@pytest.mark.long
def test_soak40(play):
    # about a whole campaign's worth of missions, with the history the game itself grows
    play_soak(play, 40, past_old_limit=True, cutscenes=True)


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
