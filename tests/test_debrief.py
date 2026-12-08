"""The guests' mission summary (CoopDebrief, CoopDebriefScreen). A hosts, B (and C) join as guests.

The host's game runs the mission summary and the after-action report alone. Back on the Avenger, each guest's summary
lists the whole squad from the host's campaign: each soldier's player, status with the days to heal, promotion,
career kills, missions and kills in the mission. Its lines must read as the host's after-action report: the host stops
there (@waitpostmission UIAfterAction), which logs one "afteraction soldier:" line per soldier, and each guest logs one
"debrief soldier:" line per soldier. The kills in the mission are the host's count, which it sends with the result at
the mission's end ("mission report: sending the kills in mission"). Until the host's post-mission screens end, the
summary, and the status line once the guest closes it, say that the guest waits for the host.

Each @shot has a label: a run writes it as <run folder>\\guide\\<label>.png (tests/test_guide.py's Shots).
"""
import re

from coopkit.runner import RunResult, Scenario
from tests.test_guide import WAIT, Shots, drawn
from tests.test_mission import LAUNCH, NAME_STEP, SQUAD
from tests.test_strategy import GUEST, HOST, PER_PLAYER

AFTER_ACTION = re.compile(r"CoopExp: afteraction soldier: (.*)")
DEBRIEF = re.compile(r"CoopDebrief: debrief soldier: (.*)")
SENT = re.compile(r"CoopReport: mission report: sending the kills in mission \d+: (.*)")
PAST = re.compile(r"CoopExp: pastkills unit=(\d+) owner=1 kills=(\d+)")
PAST_KILLS = 2   # the guest's second soldier's kills before the mission (@pastkills)
# the fields both lines carry
SHARED = ("unit", "name", "status", "days", "promote", "kills", "missions")
SUMMARY = "CoopDebriefScreen"
HOST_WAIT = "Waiting for Ann to finish reviewing the mission."
# the host stops at its after-action report; once each guest's summary is up, it clicks through to the Avenger
AFTER_ACTION_STOP = ["1|@markloaded", "1|@winmission", "1|@waitpostmission UIAfterAction"]
HOST_END = ["5|@waitpostmission", "2|@dismiss", "1|@sendfp", "1|@histinfo"]


def soldiers(pattern: re.Pattern, log: str) -> dict[str, dict[str, str]]:
    """unit id -> that soldier's fields ("status" -> "KIA", ...), from a log's lines of one kind."""
    found = {}
    for line in pattern.findall(log):
        fields = dict(part.split("=", 1) for part in line.rstrip("\r").split("; "))
        found[fields["unit"]] = fields
    return found


def summary_problems(result: RunResult, guest: str) -> list[str]:
    """The guest's summary lists the soldiers of the host's after-action report, each with the report's values."""
    host = soldiers(AFTER_ACTION, result.logs.get("A", ""))
    seen = soldiers(DEBRIEF, result.logs.get(guest, ""))
    if not host:
        return ["A: no afteraction soldier lines"]
    if sorted(seen) != sorted(host):
        return [f"{guest}: the summary lists units {sorted(seen)}, the after-action report {sorted(host)}"]
    return [f"{guest}: unit {unit} {field}={seen[unit][field]!r}, the after-action report's {host[unit][field]!r}"
            for unit in host for field in SHARED if seen[unit][field] != host[unit][field]]


def mission_kill_problems(result: RunResult, guest: str) -> list[str]:
    """The guest's summary shows, for every soldier, the kills in the mission the host counted and sent."""
    sent = SENT.findall(result.logs.get("A", ""))
    if len(sent) != 1:
        return [f"A: {len(sent)} lines with the kills in the mission sent, expected 1"]
    host = dict(pair.split("=", 1) for pair in sent[0].rstrip("\r").split())
    return [f"{guest}: unit {unit} mission kills={s['mission kills']!r}, the host sent {host.get(unit)!r}"
            for unit, s in soldiers(DEBRIEF, result.logs.get(guest, "")).items() if s["mission kills"] != host.get(unit)]


def career_problems(seen: dict[str, dict[str, str]]) -> list[str]:
    """No soldier's career kills are fewer than its kills in the mission, and a first mission's career kills are those."""
    return [f"B: unit {unit} has {s['kills']} career kills, {s['mission kills']} in the mission"
            for unit, s in seen.items() if s["mission kills"] not in ("", "-1") and int(s["kills"]) < int(s["mission kills"])]


def test_debrief(play):
    # Two players, two soldiers each (@tagsquad: squad slots 0 and 1 the host's, 2 and 3 the guest's). The guest's
    # second soldier is a veteran: it has kills and a mission from before. In the host's first turn the guest's first
    # soldier, a rookie, kills an alien (a rookie's kill is its promotion; its career kills are that one) and loses
    # health; the veteran dies and the host's second soldier is captured. The host wins and stops at its after-action
    # report. The guest's summary shows the kills in the mission the host sent (the veteran's 0, not its career kills;
    # the rookie's career line agrees with its 1), opens on its Avenger and waits for the host
    # (@shot); the guest closes it, and the status line carries the wait (@shot) until the host is back on the Avenger.
    shot = Shots()
    summary = drawn(r"CoopDebrief\w+", SUMMARY, "")
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + [f"1|@pastkills newest:ownerany:1 {PAST_KILLS}"] + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@kill alien owner:1", "1|@damage owner:1 2",
           "1|@kill newest:owner:1", "1|@capture newest:owner:0"] + AFTER_ACTION_STOP
        + ["1|@waitloaded 3", "1|@waitactivity 1 Reading the mission summary", "1|@signal",
           "1|@waitactivity 1 Looking around"]
        + HOST_END,
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitstrategy", f"1|@waitscreen {SUMMARY} 300",
           shot("B", "debrief", 3, shows=(
               drawn("CoopDebriefTitle", SUMMARY, "MISSION SUMMARY"),
               drawn("CoopDebriefMission", SUMMARY, r"\S.*: Mission successful"),
               drawn(r"CoopDebriefPlayer\d", SUMMARY, "Ann"), drawn(r"CoopDebriefPlayer\d", SUMMARY, "Bob"),
               drawn(r"CoopDebriefStatus\d", SUMMARY, "KIA"), drawn(r"CoopDebriefStatus\d", SUMMARY, "CAPTURED"),
               drawn(r"CoopDebriefStatus\d", SUMMARY, r".*WOUNDED +\d+ \w+"),
               drawn(r"CoopDebriefPromotion\d", SUMMARY, r"Promoted to \w+"),
               drawn("CoopDebriefWait", SUMMARY, re.escape(HOST_WAIT)),
               drawn("CoopDebriefClose", SUMMARY, "Close"))),
           # the guest keeps the summary open until the host has seen it read (its game answers late while its
           # after-action cinematic runs, and its @waitactivity polls once a second)
           "1|@waitsignal 120", "1|@clickui CoopDebriefClose",
           shot("B", "debrief-closed", 2, shows=(WAIT + re.escape(HOST_WAIT),), hides=(summary,)),
           "1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"],
    }, normal_graphics=True, timeout=1500))
    seen = soldiers(DEBRIEF, result.logs.get("B", ""))
    want = {  # (owner, status pattern, mission kills, promotion pattern) of each soldier the steps changed
        "the guest's soldier with the kill": ("1", r".*WOUNDED", "1", r"Promoted to \w+"),
        "the guest's dead soldier": ("1", "KIA", "0", ""),
        "the host's captured soldier": ("0", "CAPTURED", "0", ""),
    }
    rows = [(s["owner"], s["status"], s["mission kills"], s["promotion"]) for s in seen.values()]
    missing = [f"B: no summary line for {what} {row}" for what, row in want.items()
               if not any(all(re.fullmatch(p, v) for p, v in zip(row, r)) for r in rows)]
    owners = sorted(s["owner"] for s in seen.values())
    past = PAST.findall(result.logs.get("A", ""))
    veteran = seen.get(past[0][0]) if len(past) == 1 else None
    result.check({
        "A": ["afteraction soldier:"],
        "B": ["debrief: summary up with 4 soldiers", "debrief: closed by the player", "debrief: Ann is back on the Avenger"],
    }, match={"A": [rf"kill unit=\d+ owner=-1 dead=true by=\d+ kills=1",
                    r"kill unit=\d+ owner=1 dead=true by=0 kills=0", r"capture unit=\d+ owner=0",
                    r"damage unit=\d+ owner=1 hp=[1-9]\d* dead=false"]},
        also=summary_problems(result, "B") + mission_kill_problems(result, "B") + missing
        + ([] if owners == ["0", "0", "1", "1"] else [f"B: the summary's owners {owners}, expected two each"])
        + ([] if veteran and (veteran["kills"], veteran["mission kills"]) == (str(PAST_KILLS), "0")
           else [f"B: the veteran {past} reads {veteran}, expected kills={PAST_KILLS} and mission kills=0"])
        + career_problems(seen)
        + shot.save(result) + shot.problems(result))


def guest(slot: int) -> list[str]:
    return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
            "1|@waittactical", "1|@waitstrategy", f"1|@waitscreen {SUMMARY} 300", "5|@clickui CoopDebriefClose",
            "1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"]


def test_debrief_three(play):
    # Three players, one soldier each (@tagowners 0 1 2). Player 2's soldier kills an alien, and the host wins. Each
    # guest's summary lists the whole squad, the other players' soldiers too, each with its owner and the host's
    # after-action report's values.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              "1|@waitloaded 2", "1|@squad 3", "1|@tagowners 0 1 2",
              "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies", "2|@launch MissionSource_GuerillaOp",
              "1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 2",
              "1|@kill alien owner:2", "1|@markloaded", "1|@winmission", "1|@waitpostmission UIAfterAction",
              "1|@waitloadedsince 2"] + HOST_END,
        "B": guest(1),
        "C": guest(2),
    }, timeout=1800))
    owners = {key: {unit: s["owner"] for unit, s in soldiers(DEBRIEF, result.logs.get(key, "")).items()}
              for key in ("B", "C")}
    result.check({
        "B": ["debrief: summary up with 3 soldiers"], "C": ["debrief: summary up with 3 soldiers"],
    }, also=summary_problems(result, "B") + summary_problems(result, "C")
        + [f"{key}: the summary's owners {sorted(o.values())}, expected 0, 1, 2" for key, o in owners.items()
           if sorted(o.values()) != ["0", "1", "2"]]
        + ([] if owners["B"] == owners["C"] else [f"the guests' owners differ: B {owners['B']}, C {owners['C']}"]))


def test_debrief_reload(play):
    # Two soldiers, one each (@tagowners 0 1). The host wins and stops at its after-action report; B's summary is up
    # and unread. Player C then joins: the host sends the campaign to every guest, and B's Avenger reloads (CoopEnterAvenger
    # has no slot filter). B's summary comes back while B has not closed it. C, who joined after the return, gets none.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + ["1|@players 3", "1|@squad 2", "1|@tagowners 0 1",
                                         "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2"] + AFTER_ACTION_STOP + ["1|@waitloaded 3", "1|@waitguests 2"] + HOST_END,
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitstrategy", f"1|@waitscreen {SUMMARY} 300",
           "1|@waitmapchange", "1|@waitstrategy", f"1|@waitscreen {SUMMARY} 300", "5|@clickui CoopDebriefClose",
           "1|@waitlinegone reviewing the mission", "1|@waitfp 600", "1|@histinfo"],
        "C": ["1|@remember 127.0.0.1 {port} 2", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
              "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"C": ("B", "debrief: summary up with")}, timeout=1800))
    shown = result.logs.get("B", "").count("debrief: summary up with 2 soldiers")
    result.check({
        "B": ["debrief: closed by the player"], "C": ["entering the Avenger with the host's campaign"],
    }, forbid={"C": ["debrief: summary up"]},
        also=summary_problems(result, "B")
        + ([] if shown == 2 else [f"B: the summary came up {shown} times, expected 2 (before and after C's join)"]))
