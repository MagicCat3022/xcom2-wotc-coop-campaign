"""The guests' post-mission screens: the game's own, read-only, with the host's data. A hosts, B (and C) join as guests.

The host's game runs its post-mission screens alone. A guest shows the same screens with the host's data: the mission
summary on the mission map (CoopMissionSummaryView, with the numbers the host sends at the mission's end:
CoopMissionReport), then on its Avenger the after-action line-up (CoopAfterActionView), the loot recovered
(CoopLootRecoveredView) and the rewards recap (CoopRewardsRecapView), from the host's campaign (CoopDebrief). Each card
of the line-up has a tab with its soldier's player, on the host's line-up too (CoopLineupOwner). Each guest screen must
show what the host's shows: the host logs what its screens show as its harness clicks through them (CoopExperiments
.AfterAction: "afteraction summary:", "afteraction soldier:" per card, "afteraction loot:", "afteraction recap:"), and
the guest logs the same fields for its own ("summary: shows", "afteraction soldier:" with @waitpostmission UIAfterAction,
"loot: up", "rewards recap: up"). Until the host's post-mission screens end, the guest's status line, once its own
screens are over, says that the guest waits for the host.

The scenarios keep the guests' end screens (Scenario.end_screens): each step continues one as its player's Continue
does (@endscreen). Each @shot has a label: a run writes it as <run folder>\\guide\\<label>.png (tests/test_guide.py's
Shots).
"""
import re

from coopkit.runner import RunResult, Scenario
from tests.test_guide import TAG, WAIT, Shots, drawn
from tests.test_mission import LAUNCH, NAME_STEP, SQUAD
from tests.test_strategy import GUEST, HOST, PER_PLAYER

SOLDIER = re.compile(r"CoopExp: afteraction soldier: (.*)")
HOST_SUMMARY = re.compile(r"CoopExp: afteraction summary: (.*)")
GUEST_SUMMARY = re.compile(r"CoopSummary: summary: shows ([^;]*); (.*)")
HOST_LOOT = re.compile(r"CoopExp: afteraction loot: (.*)")
GUEST_LOOT = re.compile(r"CoopDebrief: loot: up from XComHQ of frame \d+: (.*)")
HOST_RECAP = re.compile(r"CoopExp: afteraction recap: (.*)")
GUEST_RECAP = re.compile(r"CoopDebrief: rewards recap: up for mission \d+: (.*)")
# the fields of a card the host's and the guest's line-up both show
SHARED = ("unit", "name", "status", "days", "promote", "kills", "missions", "player")
HOST_WAIT = "Waiting for Ann to finish reviewing the mission."
LINEUP = drawn(r"CoopLineupName\d", "CoopAfterActionView", "")
# the host stops at its after-action line-up; HOST_END clicks through the rest of its post-mission screens
AFTER_ACTION_STOP = ["1|@markloaded", "1|@winmission", "1|@waitpostmission UIAfterAction"]
HOST_END = ["5|@waitpostmission", "2|@dismiss", "1|@sendfp", "1|@histinfo"]
# a guest's: the summary closed on the mission map, the line-up logged once it takes input
TO_LINEUP = ["1|@waittactical", "1|@waitscreen CoopMissionSummaryView 300", "1|@endscreen",
             "1|@waitpostmission UIAfterAction"]
# then the line-up, the loot and the rewards recap continued in turn
AFTER_LINEUP = ["1|@endscreen", "1|@waitscreen CoopLootRecoveredView 60", "1|@endscreen",
                "1|@waitscreen CoopRewardsRecapView 60", "1|@endscreen"]


def soldiers(log: str, screen: str) -> dict[str, dict[str, str]]:
    """unit id -> the fields ("status" -> "KIA", ...) of that soldier's card on a line-up of this screen class."""
    found = {}
    for line in SOLDIER.findall(log):
        fields = dict(part.split("=", 1) for part in line.rstrip("\r").split("; "))
        if fields["screen"] == screen:
            found[fields["unit"]] = fields
    return found


def lineup_problems(result: RunResult, guest: str) -> list[str]:
    """The guest's line-up has the cards of the host's, each with the host's values and player."""
    host = soldiers(result.logs.get("A", ""), "UIAfterAction")
    seen = soldiers(result.logs.get(guest, ""), "CoopAfterActionView")
    if not host:
        return ["A: no afteraction soldier lines of its line-up"]
    if sorted(seen) != sorted(host):
        return [f"{guest}: the line-up has units {sorted(seen)}, the host's {sorted(host)}"]
    return [f"{guest}: unit {unit} {field}={seen[unit][field]!r}, the host's {host[unit][field]!r}"
            for unit in host for field in SHARED if seen[unit][field] != host[unit][field]]


def same_problems(result: RunResult, guest: str, what: str, host_line: re.Pattern, guest_line: re.Pattern) -> list[str]:
    """The guest's screen logged the one line of what the host's logged."""
    host = [line.rstrip("\r") for line in host_line.findall(result.logs.get("A", ""))]
    seen = [line.rstrip("\r") for line in guest_line.findall(result.logs.get(guest, ""))]
    if len(host) != 1:
        return [f"A: {len(host)} lines of its {what}, expected 1"]
    return [] if seen and all(s == host[0] for s in seen) else [f"{guest}: its {what} shows {seen}, the host's {host[0]!r}"]


def screens_problems(result: RunResult, guest: str) -> list[str]:
    """The guest's loot and rewards recap show the host's."""
    return (same_problems(result, guest, "loot", HOST_LOOT, GUEST_LOOT)
            + same_problems(result, guest, "rewards recap", HOST_RECAP, GUEST_RECAP))


def summary_problems(result: RunResult, guest: str, title: str) -> list[str]:
    """The guest's mission summary has this title and the numbers of the host's."""
    host = [line.rstrip("\r") for line in HOST_SUMMARY.findall(result.logs.get("A", ""))]
    seen = GUEST_SUMMARY.findall(result.logs.get(guest, ""))
    if len(host) != 1 or len(seen) != 1:
        return [f"{len(host)} host summary lines and {len(seen)} of {guest}'s, expected one each"]
    return ([] if seen[0][0] == title else [f"{guest}: the summary's title {seen[0][0]!r}, expected {title!r}"]) + (
        [] if seen[0][1].rstrip("\r") == host[0] else [f"{guest}: the summary shows {seen[0][1]!r}, the host's {host[0]!r}"])


def test_debrief(play):
    # Two players, two soldiers each (@tagsquad: squad slots 0 and 1 the host's, 2 and 3 the guest's). In the host's
    # first turn the guest's first soldier, a rookie, kills an alien (a rookie's kill is its promotion) and loses
    # health; the guest's second soldier dies and the host's second soldier is captured. The host wins and stops at
    # its line-up (@shot: each card's tab names its player). The guest's summary on the mission map shows the host's
    # numbers (@shot); its line-up on the Avenger has the host's cards and tabs (@shot), its loot and rewards recap the
    # host's (@shot each). Once the guest has ended them, its status line carries the wait for the host (@shot) until
    # the host is back on the Avenger.
    shot = Shots()
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@kill alien owner:1", "1|@damage owner:1 2",
           "1|@kill newest:owner:1", "1|@capture newest:owner:0"] + AFTER_ACTION_STOP
        + [shot("A", "debrief-host", 2, shows=(drawn(r"CoopLineupName\d", "UIAfterAction", "Ann"),
                                               drawn(r"CoopLineupName\d", "UIAfterAction", "Bob"))),
           "1|@waitloaded 3", "1|@waitactivity 1 Reviewing the mission", "1|@signal", "1|@waitsignal 300"]
        + HOST_END,
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitscreen CoopMissionSummaryView 300",
           shot("B", "debrief-summary", 2, shows=(r"shot: screens .*CoopMissionSummaryView",), hides=(TAG,)),
           "1|@endscreen", "1|@waitpostmission UIAfterAction",
           shot("B", "debrief", 2, shows=(drawn(r"CoopLineupName\d", "CoopAfterActionView", "Ann"),
                                          drawn(r"CoopLineupName\d", "CoopAfterActionView", "Bob")), hides=(TAG,)),
           # the guest keeps its line-up until the host has seen it reviewing (its @waitactivity polls once a second)
           "1|@waitsignal 120", "1|@endscreen", "1|@waitscreen CoopLootRecoveredView 60",
           shot("B", "debrief-loot", 2, shows=(r"shot: screens .*CoopLootRecoveredView",)), "1|@endscreen",
           "1|@waitscreen CoopRewardsRecapView 60",
           shot("B", "debrief-recap", 2, shows=(r"shot: screens .*CoopRewardsRecapView",)), "1|@endscreen",
           shot("B", "debrief-closed", 2, shows=(WAIT + re.escape(HOST_WAIT),), hides=(LINEUP,)), "1|@signal",
           "1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"],
    }, end_screens=True, normal_graphics=True, timeout=1500))
    seen = soldiers(result.logs.get("B", ""), "CoopAfterActionView")
    want = {  # (player, status pattern, promote) of each soldier the steps changed
        "the guest's soldier with the kill": ("1", r".*WOUNDED", "true"),
        "the guest's dead soldier": ("1", "KIA", "false"),
        "the host's captured soldier": ("0", "CAPTURED", "false"),
    }
    rows = [(s["player"], s["status"], s["promote"]) for s in seen.values()]
    missing = [f"B: no line-up card for {what} {row}" for what, row in want.items()
               if not any(all(re.fullmatch(p, v) for p, v in zip(row, r)) for r in rows)]
    result.check({
        "A": ["afteraction soldier:", "line-up owners on UIAfterAction:"],
        "B": ["summary: closed by the player", "line-up: up for mission", "line-up owners on CoopAfterActionView:",
              "line-up: continue", "loot: closed by the player", "rewards recap: closed by the player",
              "debrief: post-mission screens ended after the rewards recap", "debrief: Ann is back on the Avenger"],
    }, forbid={"B": ["opened without baton"]},  # the guest's screens are read-only: they ask for no control
        match={"A": [rf"kill unit=\d+ owner=-1 dead=true by=\d+ kills=1",
                     r"kill unit=\d+ owner=1 dead=true by=0 kills=0", r"capture unit=\d+ owner=0",
                     r"damage unit=\d+ owner=1 hp=[1-9]\d* dead=false"]},
        also=summary_problems(result, "B", "MISSION COMPLETE") + lineup_problems(result, "B")
        + screens_problems(result, "B") + missing
        + shot.save(result) + shot.problems(result))


def guest(slot: int) -> list[str]:
    return ([f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy"] + TO_LINEUP
            + AFTER_LINEUP + ["1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"])


def test_debrief_three(play):
    # Three players, one soldier each (@tagowners 0 1 2). Player 2's soldier kills an alien, and the host wins. Each
    # guest's line-up has the whole squad, the other players' soldiers too, each with its player's tab and the host's
    # values.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              "1|@waitloaded 2", "1|@squad 3", "1|@tagowners 0 1 2",
              "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies", "2|@launch MissionSource_GuerillaOp",
              "1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 2",
              "1|@kill alien owner:2", "1|@markloaded", "1|@winmission", "1|@waitpostmission UIAfterAction",
              "1|@waitloadedsince 2"] + HOST_END,
        "B": guest(1),
        "C": guest(2),
    }, end_screens=True, timeout=1800))
    players = {key: sorted(s["player"] for s in soldiers(result.logs.get(key, ""), "CoopAfterActionView").values())
               for key in ("B", "C")}
    result.check({
        "B": ["line-up owners on CoopAfterActionView:", "debrief: post-mission screens ended after the rewards recap"],
        "C": ["line-up owners on CoopAfterActionView:", "debrief: post-mission screens ended after the rewards recap"],
    }, also=lineup_problems(result, "B") + lineup_problems(result, "C")
        + [f"{key}: the line-up's players {p}, expected 0, 1, 2" for key, p in players.items() if p != ["0", "1", "2"]])


def test_debrief_reload(play):
    # Two soldiers, one each (@tagowners 0 1). The host wins and stops at its line-up; B's line-up is up and B has not
    # ended it. Player C then joins: the host sends the campaign to every guest, and B's Avenger reloads
    # (CoopEnterAvenger has no slot filter). B's line-up comes back. C, who joined after the return, gets none.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + ["1|@players 3", "1|@squad 2", "1|@tagowners 0 1",
                                         "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2"] + AFTER_ACTION_STOP + ["1|@waitloaded 3", "1|@waitguests 2"] + HOST_END,
        "B": [NAME_STEP["B"]] + GUEST + TO_LINEUP
        + ["1|@waitmapchange", "1|@waitstrategy", "1|@waitpostmission UIAfterAction"] + AFTER_LINEUP
        + ["1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"],
        "C": ["1|@remember 127.0.0.1 {port} 2", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
              "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"C": ("B", "line-up owners on CoopAfterActionView:")}, end_screens=True, timeout=1800))
    shown = result.logs.get("B", "").count("line-up: up for mission")
    result.check({
        "B": ["debrief: post-mission screens ended after the rewards recap"],
        "C": ["entering the Avenger with the host's campaign"],
    }, forbid={"C": ["line-up: up for mission"]},
        also=lineup_problems(result, "B")
        + ([] if shown == 2 else [f"B: the line-up came up {shown} times, expected 2 (before and after C's join)"]))
