"""Missions with three or four players: A hosts, B is player 1, C is player 2, D is player 3, one soldier each.

Guests connect only to the host, so the host relays a guest's frames to every guest as a whole history and forwards a
switch from one guest to another once every guest has acknowledged those frames (CoopTacticalNet). A round runs host
group, player 1, player 2 (player 3), aliens.
"""
import re

from coopkit.runner import Scenario
from tests.test_endgame import PROBE, TIMED_MISSIONS, kismet_counters
from tests.test_mission import vis_problems
from tests.test_resync import ENTER_PAUSED
from tests.test_strategy import PER_PLAYER

# the host's campaign is grown first, so a relay of the mission's history takes several batches (CoopHistoryPacer)
RELAY_KB = 3000
MISSION = ["1|@squad 3", "1|@tagowners 0 1 2", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
           "2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@markloaded", "1|@missionstart",
           "1|@waitmyturn", "1|@waitloadedsince 2"]
# the host plays a group whose guest is gone: right away once the host pressed Take over now (is away), or later (has
# left)
TAKEOVER = r"player 2 (has left|is away): the host takes over initiative"
# a dropped guest's soldiers wait for it with no time limit: the host presses Take over now 5 s after its wait box says
# that the guest dropped
TAKE_OVER = ["1|@waitline ago. Their soldiers wait", "5|@clickui CoopTakeOverButton"]
HANDOFF = "handoff: switch sent, watching player 1"


def guest(slot: int) -> list[str]:
    return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
            "1|@waittactical"]


def test_relay(play):
    # Mission 1: player 1 ends the mission on its turn. The host runs the end and relays nothing, so in mission 2
    # the host's first handoff completes (B's first @waitmyturn there times out when it does not).
    # Mission 2: player 1 ends its turn; the host relays its frames to both guests and holds its switch to player 2.
    # Player 2 quits while the relay arrives (its InGameData holds two batches) and stays offline; its soldiers wait
    # for it until the host presses Take over now, 5 s after the drop. The host sends the relay again to player 1 and,
    # once player 1 has the frames and the host pressed the button, plays player 2's group itself (A's @waitmyturn
    # after its first handoff times out when it does not). The host's next handoff to player 1 completes, and player
    # 1's switch to player 2 goes back to the host.
    # At player 1's second turn in mission 2, its visibility manager holds no frame from before the history it received
    # last (@vischeck, vis_problems).
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {RELAY_KB}",
              "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2", "1|@waitloaded 2", "1|@hud"] + MISSION
             + ["2|@endturn", "1|@passturns", "1|@waitpostmission", "1|@waitguests 2"] + MISSION
             + ["2|@endturn"] + TAKE_OVER + ["1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
                "1|@waitmyturn", "1|@histinfo"],
        "B": guest(1) + ["1|@waitmyturn", "2|EndBattle true", "1|@waitstrategy", "1|@waittactical", "1|@waitmyturn",
                         "2|@endturn", "1|@waitmyturn", "1|@vischeck", "1|@waitfp 600", "1|@histinfo", "2|@endturn"],
        "C": guest(2) + ["1|@waitstrategy", "1|@waittactical", "1|@waitindata 1000", "0.01|@quit"],
    }, apart=("C",), timeout=2400))
    a = result.logs["A"]
    counts = {TAKEOVER: len(re.findall(TAKEOVER, a)), HANDOFF: a.count(HANDOFF)}
    result.check({
        "A": ["mission ended on player 1's turn: running its end here",
              "history transfer dropped: a connection closed",
              "host: the relay transfer was dropped: it goes out again to the guests still connected",
              "guest slot 2 disconnected; its soldiers wait for it in the mission"],
        "B": ["mission ended on this machine's turn: frames sent to the host",
              "guest: the host dropped the history it was sending: removed"],
    }, also=vis_problems("B", result.logs.get("B", "")) + ([] if counts == {TAKEOVER: 2, HANDOFF: 3} else [
        f"A: {counts[TAKEOVER]} takeovers of player 2's group (2 expected), {counts[HANDOFF]} handoffs to player 1 "
        f"(3 expected: mission 1, mission 2 rounds 1 and 2)"]))


def test_relay_bystanderdrops(play):
    # Four players on a Hack-family Guerrilla Op. Player 1 sets the kismet probe in its turn and hands over to
    # player 2: the host relays player 1's frames to the three guests and holds the switch. Player 3, who is not the
    # switch's target, quits while the relay arrives and stays offline; its soldiers wait for it until the host presses
    # Take over now, 5 s after the drop. The host sends the relay again to players 1 and 2, then forwards the switch
    # with the kismet state it applied from player 1: player 2 plays its turn with the probe (C's @waitmyturn times out
    # when the switch never comes) and hands over to player 3, whose group the host plays (A's second @waitmyturn). The
    # host ends that turn and its round-2 turn, then sends its fingerprint; players 1 and 2 compare in their round-2
    # turns.
    launch, names = TIMED_MISSIONS["hack"]
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {RELAY_KB}",
              "1|@hostcoop {port}", PER_PLAYER,
              "0.01|@players 4", "1|@waitguests 3", "1|@waitloaded 3", "1|@hud", "1|@squad 4",
              "1|@tagowners 0 1 2 3"] + launch
             + ["1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 3",
                "1|@kismetvars", "2|@endturn"] + TAKE_OVER
             + ["1|@waitmyturn", "1|@kismetvars", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
                "1|@histinfo"],
        "B": guest(1) + ["1|@waitmyturn", "1|@kismetvars", f"1|@kismetset {PROBE} 7", "2|@endturn", "1|@waitmyturn",
                         "1|@waitfp 600", "1|@histinfo", "2|@endturn"],
        "C": guest(2) + ["1|@waitmyturn", "1|@kismetvars", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600",
                         "1|@histinfo"],
        "D": guest(3) + ["1|@waitindata 1000", "0.01|@quit"],
    }, apart=("D",), timeout=1800))
    probes = {key: [values[PROBE] for values in kismet_counters(result.logs[key], names)] for key in "ABC"}
    also = [] if probes == {"A": ["0", "7"], "B": ["0"], "C": ["7"]} else [
        f"kismet probe at each turn start: {probes}, expected A 0 then 7, B 0, C 7 (player 2 sees player 1's probe)"]
    also += [f"{key}: WARNING kismet state not applied" for key in "ABC"
             if "WARNING kismet state not applied" in result.logs[key]]
    result.check({
        "A": ["history transfer dropped: a connection closed",
              "host: the relay transfer was dropped: it goes out again to the guests still connected",
              "guest slot 3 disconnected; its soldiers wait for it in the mission", "forwarded switch to player 2"],
        "C": ["guest: the host dropped the history it was sending: removed",
              "switch turn received: taking over initiative"],
    }, match={"A": [r"player 3 (has left|is away): the host takes over initiative"]}, also=also)


# the Armory's owner row on soldier 4 (outside the squad of three), selected, three presses of Right from nobody: host,
# player 2, player 3
OWNER_CLICKS = ["1|@armory 4", "2|@listselect last", "1|@input RIGHT", "1|@input RIGHT", "1|@input RIGHT",
                "1|@closescreen UIArmory_MainMenu", "1|@hud"]
# Squad Select's owner strip under the leftmost soldier: squad index 1 of four (UISquadSelect.SlotListOrder 1, 0, 2, 3).
# Two clicks on its right arrow from the host only preview: player 2, then player 3; the click on the hint under the strip
# and the game's question's Give hand the soldier to player 3 (squad slot 1 -> player 2 in the logs, which count from 0).
SQUAD_SLOT_CLICKS = ["1|@squadselect", "2|@squadowner 1 next", "1|@squadowner 1 next", "1|@squadowner 1 give",
                     "1|@dialogok", "2|@closescreen UISquadSelect", "1|@hud"]
JOINED = re.compile(r"partner joined: player slot (\d) \(wanted (\d)\)")
REOPENED = ("host: mission built, server reopened", "host: back on the Avenger: server reopened")
# a ping's sound on one machine (CoopPingMark.Show)
PING_SOUND = "sound=TacticalUI_Waypoint playing="


CHAT_LINE = "Bob in the mission"


def test_threeplayers(play):
    # A campaign hosted as players host one (@hostcoop), two guests join (player 2 first), and nobody sets the
    # number of players. The host gives soldier 4 to player 3 on the Armory's owner row and Squad Select's leftmost
    # soldier to player 3 on the owner strip under it. One mission: the host's group, player 2's, then player
    # 3's, who ends the mission in its turn; everyone goes back to the Avenger. The host closes its server for the
    # mission build and the return, and each guest asks for its own slot when it comes back. B tries to reconnect every
    # 45 s and C every 3 s, so C says hello first after a reopen. Player 2 pings one of its soldiers in its turn: the
    # host forwards the ping to both guests, and each guest plays the ping's sound once (the sender ignores its own
    # ping coming back). Player 2 then says a line: every machine logs it once, the sender too (it ignores its own
    # line coming back).
    # C had slot 1 in an older campaign of this host and still remembers it (@remember writes XComCoopGuest.ini as
    # that campaign left it); it joins after B, who holds slot 1 (was test_staleslot_secondguest). B answers the roll
    # call that C's claim starts, so C is another player: it gets slot 2 and counts. The checks of that join:
    # 1. the host logs the hello for slot 1 that a connected guest holds, then C's join as slot 2 (wanted 1), and
    #    the campaign has three players (never four);
    # 2. C's log shows "slot wanted=1", and every slot the host gives C is 2: its first join, the mission build and
    #    the return (C claims slot 2 at the mission build and the return, and keeps it);
    # 3. C's soldier is flagged with owner 2.
    # When C joins, the host sends its campaign again and B, on the Avenger, opens it again: B pauses the world first
    # (CoopDeparture), under the game's loading movie. B's game crashed in 3 of 36 runs before that pause (a Wwise
    # callback read GWorld during the map change, about 2 % of departures with no pause), so no single run shows the
    # crash: the pause lines are the check.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "1|@waitguests 2", "1|@waitloaded 2",
              "1|@hud"] + OWNER_CLICKS
             + ["1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + SQUAD_SLOT_CLICKS
             + ["1|@squad 3", "1|@tagowners 0 1 2", "2|@launch MissionSource_GuerillaOp", "1|@waittactical",
                "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 2", "2|@endturn",
                "1|@passturns", "1|@waitpostmission", "1|@waitguests 2", "1|@sendfp", "1|@histinfo"],
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@reconnectinterval 45", "1|@waittactical",
              "1|@waitmyturn", "1|@pingat owner:1", "1|@say Bob in the mission", "2|@endturn", "1|@passturns",
              "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
        "C": guest(1) + ["1|@waitmyturn", "2|EndBattle true", "1|@waitstrategy", "1|@waitfp 600", "1|@ownerof 4",
                         "1|@histinfo"],
    }, start_after={"C": ("B", "the host gave us player slot 1")}, timeout=2400))
    a = result.logs["A"]
    given = re.findall(r"the host gave us player slot (\d)", result.logs["C"])
    # the first hello after each reopen of the host's server: C's in at least one, so a hello claimed slot 2 while
    # slot 1 was free
    first = [m.group(1) for at in REOPENED if (pos := a.find(at)) >= 0 and (m := JOINED.search(a, pos))]
    result.check({
        "A": ["partner said hello for slot 1, which a connected guest holds",
              "partner joined: player slot 2 (wanted 1)", "players 3 (player 2 joined)"],
        "B": ["guest: reconnected, given player 1"],
        "C": ["guest: reconnected, given player 2", "mission ended on this machine's turn: frames sent to the host",
              "slot wanted=1"],
    }, forbid={"A": ["players 4"]},
       match={"A": [r"soldier \d+ -> player 2", r"squad slot 1 -> player 2 coop id=\d+ players=3 ",
                    r"host: guests back \[\d,\d\] of \[1,2\] : sending the mission"],
              "B": ENTER_PAUSED,
              "C": [r"ownerof 4 id=\d+ owner=2", r"flag unit=\d+ owner=2 "]},
       also=[f"{key}: {line!r} {count} times, not 2 (the mission build and the return)"
             for key, line in (("B", "guest: reconnected, given player 1"), ("C", "guest: reconnected, given player 2"))
             if (count := result.logs[key].count(line)) != 2]
       + [f"{key}: the ping's sound {count} times, not once" for key in ("B", "C")
          if (count := result.logs[key].count(PING_SOUND)) != 1]
       # the host forwards player 2's line to both guests, its sender too, which drops the copy that comes back
       + [f"{key}: the line {CHAT_LINE!r} {count} times in its log, not once" for key in ("A", "B", "C")
          if (count := len(re.findall(rf"chat Player 2: {CHAT_LINE}", result.logs[key]))) != 1]
       + ([] if "2" in first else [f"A: the first hellos after the reopens came from slots {first}: C never said "
                                   "hello first, so the run did not test a claim of slot 2 with slot 1 free"])
       + ([] if len(given) >= 3 and set(given) == {"2"} else
          [f"C: slots from the host {given}, not only 2 (the first join, the mission build and the return)"]))


def test_relay_rejoin(play):
    # Player 3 (C) quits in player 2's turn and starts again. When C has its slot back, the host sends the mission
    # history again and waits only for C's ack: player 2 (B) plays the mission and acknowledges that send with
    # "CoopHistoryAck". Then the host tells C to load the map. From its turn's start B holds its answer to the next
    # history mark (@holdmark 15): the first mark of that history, which the host wrote once C had its slot back, so its
    # rest reaches B and C 15 s later. B ends its turn at once and sends its turn frames as its whole history, as the
    # host's send replaced the base a partial history applies on (runs 20261207-042911 and -054118: "Base size
    # mismatch", then the host read the empty history C sent when asked for one, and crashed; in run
    # 20261207-063711 B held the history's last mark, the history was in, and no race ran). The host relays B's frames
    # while C loads the map, and C acknowledges them: the relay waits behind the rest of the join history, in batches
    # of its own (in run 20261207-070117 it shared one with that history's end and reached neither guest).
    # The host forwards B's switch to C once C has the frames; C's turn waits until C watches the mission and then
    # starts. Round 2 runs host, B, C; the fingerprints are compared in it. At the second turns of B and of C's second
    # process, the copy's visibility manager holds no frame from before the history it received last (@vischeck).
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              "1|@waitloaded 2", "1|@hud"] + MISSION
             + ["2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": guest(1) + ["1|@waitmyturn", "1|@holdmark 15", "0.01|@endturn", "1|@waitmyturn", "1|@vischeck",
                         "1|@waitfp 600", "1|@histinfo", "2|@endturn"],
        "C": guest(2) + ["1|@waitbanner 'S TURN (player 1)", "0.01|@quit"],
    }, restart={"C": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "2|@endturn",
                      "1|@waitmyturn", "1|@vischeck", "1|@waitfp 600", "1|@histinfo"]}, timeout=2400))
    result.check({
        "A": ["guest slot 2 disconnected; its soldiers wait for it in the mission",
              "host: player 2 joined the running mission: sending the mission history",
              "mission history sent to guests, waiting for the acks of [2]",
              "full history received from a guest (resent instead of a partial one)",
              "player 2 is back: its turn starts again from the hand-over; switch sent again for initiative"],
        "B": ["test: the answer to history mark",
              "turn frames go to the host as this game's whole history: the host's whole history is on its way here"],
        "C": ["slot wanted=2", "the host gave us player slot 2", "loading the host's mission as a watcher:",
              "switch turn received: taking over initiative"],
    }, forbid={"A": ["Multiplayer has encountered a problem with receiving partial history information"]},
       match={"A": [r"relay acknowledged: player 2 is away: its turn waits for it"]},
       also=vis_problems("B", result.logs.get("B", "")) + vis_problems("C", result.logs.get("C", "")))


# a turn banner a copy shows (CoopTurnBanner.Show), with the player whose turn it names
BANNER = re.compile(r"turn banner: .* \(player (-?\d+)\)")


def entering_banner(text: str) -> str:
    """The player named by the first turn banner a copy shows after it enters a running mission ("watching from
    frame"), or "" when it shows none."""
    at = text.find("watching from frame")
    m = BANNER.search(text, at) if at >= 0 else None
    return m[1] if m else ""


def test_relay_rejoin_banner(play):
    # Player 3 (C) quits in player 2's (B's) turn and starts again. B keeps its turn until C watches the mission again
    # (the toast that C is back), so C enters the mission in B's turn. C's first banner names B: the host answers C's
    # "CoopWatching" with the turn whose banner it shows (CoopTurnBanner), and the mission history C loaded names the
    # host's group until B hands its turn over. Then B ends its turn, C plays its own, and the round goes on to the
    # host's second turn.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              "1|@waitloaded 2", "1|@hud"] + MISSION + ["2|@endturn", "1|@waitmyturn", "1|@histinfo"],
        "B": guest(1) + ["1|@waitmyturn", "1|@waittoast is back", "2|@endturn", "1|@histinfo"],
        "C": guest(2) + ["1|@waitbanner 'S TURN (player 1)", "0.01|@quit"],
    }, restart={"C": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitwatching", "1|@waitmyturn",
                      "2|@endturn", "1|@histinfo"]}, apart=("B", "C"), timeout=2400))
    shown = entering_banner(result.logs.get("C", ""))
    result.check({
        "A": ["turn banner of the turn in progress sent to player 2: player 1"],
        "C": ["turn banner of the turn in progress: player 1"],
    }, also=[] if shown == "1" else [f"C: the first banner after entering the mission names player {shown or '(none)'}, "
                                     "not 1"])
