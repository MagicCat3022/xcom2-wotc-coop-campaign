"""The Avenger feed and the follow camera with two copies (CoopAvengerFeed, CoopAvengerFeedPanel). The player in
control opens Engineering, equips one soldier twice inside the loadout window, starts research and builds an item.
The other copy turns on "Follow <name>": its camera goes to the room the player in control is in, and no screen opens
on it. It logs and draws one line for each action. Then the guest takes control and the host watches it the same way.
"""
import re

from coopkit.runner import Scenario
from tests.test_strategy import BATON_RULES, GUEST, HOST, NEXT_PART, PART_LINE, split_parts

SENT = re.compile(r"CoopAvengerFeed: feed sent: ([^\r\n]+)")
FROM = re.compile(r"CoopAvengerFeed: feed from player (\d+): ([^\r\n]+)")
CAMERA = re.compile(r"CoopHarness: cam state=\S+ camstate=\S+ room=(\S+)")
SCREENS = re.compile(r"CoopHarness: screens ([^\r\n]+)")
# one line per action: the two loadout changes of one soldier, the research, the item
KINDS = {"equip": re.compile(r" equipped .+ with .+ and "), "research": re.compile(r" started research on "),
         "build": re.compile(r" built ")}
# the watcher's checks: the follow camera, the screens on it, the lines (CoopFeedSteps)
WATCH = ["1|@follow on", "1|@waitfollow", "2|@cam", "1|@screens", "1|@waitfeed 3", "0.5|@shot"]


def hold(tech: str, soldier: int) -> list[str]:
    """The holder's actions in Engineering: the first two change one soldier's loadout inside the loadout window. Each
    part takes its own soldier: one with a Medikit already refuses a second."""
    return ["2|@facility Storage", "3|@cam", f"1|@equip {soldier} MediumPlatedArmor", f"0.5|@equip {soldier} Medikit",
            f"1|@research {tech}", "1|@builditem Medikit"]


def part_problems(part: dict[str, str], holder: str, watcher: str, holder_slot: int) -> list[str]:
    """In one part: the holder sent one line per action and the watcher received, logged and drew each line once and
    sent none; the watcher's camera looked at the holder's room and no edit screen opened on the watcher."""
    found = []
    sent = SENT.findall(part[holder])
    for kind, pattern in KINDS.items():
        lines = [line for line in sent if pattern.search(line)]
        if len(lines) != 1:
            found.append(f"{holder}: {len(lines)} {kind} lines sent, expected 1: {lines}")
    if len(sent) != len(KINDS):
        found.append(f"{holder}: {len(sent)} lines sent, expected {len(KINDS)}: {sent}")
    received = FROM.findall(part[watcher])
    for line in sent:
        count = received.count((str(holder_slot), line))
        if count != 1:
            found.append(f"{watcher}: received {line!r} {count} times from player {holder_slot}, expected once")
        if not re.search(rf"CoopContent: shot: drawn CoopFeedText\d on CoopHUDScreen: {re.escape(line)}\r?$",
                         part[watcher], re.M):
            found.append(f"{watcher}: the shot does not show {line!r}")
    if len(received) != len(sent):
        found.append(f"{watcher}: {len(received)} lines received, the holder sent {len(sent)}")
    if SENT.search(part[watcher]):
        found.append(f"{watcher}: sent a line while it watched: {SENT.search(part[watcher]).group(1)}")
    rooms = {tag: CAMERA.findall(part[tag]) for tag in (holder, watcher)}
    if not rooms[holder] or not rooms[watcher] or rooms[watcher][0] != rooms[holder][0] or rooms[holder][0] == "Base":
        found.append(f"cameras: holder {holder} {rooms[holder]}, watcher {watcher} {rooms[watcher]}: the watcher's "
                     "first camera line names another room than the holder's")
    screens = SCREENS.findall(part[watcher])
    if not screens or "[edit]" in screens[0] or "editing=false" not in screens[0]:
        found.append(f"{watcher}: an edit screen opened while it followed: {screens[:1]}")
    return found


def test_avengerfeed(play):
    # part 1: the host holds control from the start; part 2: the guest asks, the host says yes
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["2|@hud"] + hold("AlienBiotech", 0) + ["1|@waitfp", "1|@hud", NEXT_PART,
                                                                          "1|@waitprompt", "1|@batonanswer yes"]
             + WATCH + ["1|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@hud"] + WATCH + ["1|@sendfp", NEXT_PART, "3|@batonreq", "1|@waitbaton"]
             + hold("ModularWeapons", 1) + ["1|@waitfp", "1|@histinfo"],
    }))
    first, second = split_parts(result.logs, 2)
    result.check(expect={"A": [PART_LINE, "CoopFeedSteps: follow on for player 1"],
                         "B": [PART_LINE, "CoopFeedSteps: follow on for player 0"]},
                 also=part_problems(first, "A", "B", 0) + part_problems(second, "B", "A", 1))
