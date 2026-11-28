"""Campaign soak: A hosts a cheat-start campaign, B joins as guest 1, and they play missions in a row.

Each mission: the host runs the Geoscape for three days (popups clicked away), launches the first mission the
Skyranger flies to (a Guerrilla Op is spawned when the Geoscape offers none) with a squad of four, two soldiers
per player, and waits until the guest watches it. Both play two rounds (host group, guest group, aliens); then
the host completes every objective and wins (@winmission: story missions go away once won, so the campaign
moves on), clicks through the mission end and waits until the guest is back on the Avenger. A fingerprint
barrier that survives the guest's reconnects (@syncfp / @waitsynced) ends each mission.

The host's first mission end plays a 98 s movie; the guest's connection times out meanwhile and it rejoins from
the main menu, so the guest-side waits are the ones that run again after a map change.

test_soak16 and test_soak40 run for hours: they are deselected by default (pyproject: -m "not long"); run them
with -m long.
"""
import re

import pytest

from coopkit.runner import RunResult, Scenario
from tests.test_strategy import GUEST, HOST

ROUNDS = 2
GEOSCAPE_HOURS = 72
MISSION_SECONDS = 900
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
MISSION_MARK = re.compile(r"CoopContent: mark soak mission (\d+)")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
# the smallest whole-history send that never arrived before CoopHistoryPacer (upstream run soakstory16)
OLD_LIMIT_KB = 685.36


def soak_scenario(missions: int) -> Scenario:
    host, guest = list(HOST), list(GUEST)
    for n in range(1, missions + 1):
        # @markloaded right after the mission map loads: the server is closed for the mission build then, so the
        # next guest map load is the mission it watches
        host += [f"1|@mark soak mission {n}", f"1|@geotime {GEOSCAPE_HOURS}", "1|@hud", "2|@soakmission",
                 "1|@squad 4", "1|@tagsquad", "2|@launch", "1|@waittactical", "1|@markloaded", "1|@missionstart",
                 "1|@waitmyturn", "1|@waitloadedsince 1"]
        host += ["2|@endturn", "1|@waitmyturn"] * ROUNDS
        host += ["1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss",
                 "1|@syncfp", "1|@histinfo"]
        guest += ["1|@waittactical"] + ["1|@waitmyturn", "2|@endturn"] * ROUNDS
        guest += ["1|@waitstrategy", "1|@waitsynced", f"1|@mark soak back {n}", "1|@histinfo"]
    return Scenario({"A": host, "B": guest}, timeout=600 + missions * MISSION_SECONDS)


def history_sizes(result: RunResult) -> dict[int, list[tuple[float, int]]]:
    """The host's whole-history sends (kb, states) by mission; 0 is the guest's join before mission 1."""
    sizes: dict[int, list[tuple[float, int]]] = {0: []}
    mission = 0
    for line in result.logs["A"].splitlines():
        if m := MISSION_MARK.search(line):
            mission = int(m.group(1))
            sizes[mission] = []
        elif m := HISTORY_SENT.search(line):
            sizes[mission].append((float(m.group(1)), int(m.group(2))))
    return sizes


def play_soak(play, missions: int, past_old_limit: bool = False) -> None:
    result = play(soak_scenario(missions))
    sizes = history_sizes(result)
    report = "\n".join(f"mission {n}: " + ", ".join(f"{kb} kb ({states} states)" for kb, states in sends)
                       for n, sends in sizes.items())
    (result.outdir / "history-sizes.txt").write_text(report + "\n", encoding="utf-8")
    won = WON.findall(result.logs["A"])
    print(f"\n{result.outdir}\nmissions won: {[m for m, _ in won]}\nhost history sends:\n{report}")

    result.check({
        "A": ["host: guests back [1] of [1] : sending the campaign"],
        "B": ["guest: reconnected, given player 1"],
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]})

    # every mission: the host won it with its objectives done, the guest played its turns and came back, and
    # both copies had the same campaign after it
    assert [done for _, done in won] == ["true"] * missions, f"{result.outdir}: won {won}"
    guest_turns = [e for e in result.events("B", "step") if e["cmd"] == "@endturn"]
    assert len(guest_turns) == missions * ROUNDS, f"{result.outdir}: guest ended {len(guest_turns)} turns"
    backs = [int(n) for n in re.findall(r"CoopContent: mark soak back (\d+)", result.logs["B"])]
    assert backs == list(range(1, missions + 1)), f"{result.outdir}: guest back from missions {backs}"
    host_fps = [e["fp"] for e in result.events("A", "hist")]
    guest_fps = [e["fp"] for e in result.events("B", "hist")]
    assert len(host_fps) == missions and host_fps == guest_fps, \
        f"{result.outdir}: fingerprints by mission\n  A {host_fps}\n  B {guest_fps}"
    if past_old_limit:
        # the campaign got big enough that a whole send arrived that the engine alone loses
        largest = max(kb for sends in sizes.values() for kb, _ in sends)
        assert largest >= OLD_LIMIT_KB, f"{result.outdir}: largest whole send {largest} kb, below {OLD_LIMIT_KB} kb"


def test_soak4(play):
    play_soak(play, 4)


@pytest.mark.long
def test_soak16(play):
    play_soak(play, 16, past_old_limit=True)


@pytest.mark.long
def test_soak40(play):
    # about a whole campaign's worth of missions, with the history the game itself grows
    play_soak(play, 40, past_old_limit=True)
