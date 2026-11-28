"""Missions with two copies: A hosts a cheat-start campaign, B joins as guest 1.

The host fills a squad of four, gives the last two soldiers to the guest and launches a Guerrilla Op. It closes
the connection while it builds the mission (single player: aliens and objectives) and reopens it at its first
turn; the guest goes back to the main menu, reconnects, gets the mission history and loads the map as a
watcher. At mission start the XCom group splits by owner, so a round runs host group, guest group, aliens.
"""
import re

from coopkit.runner import Scenario
from tests.test_strategy import GUEST, HOST

# squad of four, two soldiers per player, and a mission to launch
SQUAD = ["1|@squad 4", "1|@tagsquad", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"]
# the launch loads the mission map directly; its drop-ship briefing waits there for a key once the map is
# generated (@missionstart presses it)
LAUNCH = ["2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@missionstart"]


def test_mission(play):
    # one full round: host group, guest group, aliens (AI turn on the host), then the host's group again. The
    # host ends its first turn only once the guest's mission map is up (its second "CoopLoaded"). Turn order:
    # 0 XCom player, 1 host group, 2 guest group, 3 alien player. The fingerprint barrier sits in the host's
    # second turn, while the guest watches.
    play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@groups", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn",
                                     "1|@groups", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200)).check({
        "A": ["guests at launch: [1] single=true", "host: mission built, server reopened; waiting for guests [1]",
              "guest has the mission history: telling it to load the map", "split moved=2",
              "turn banner: YOUR TURN (player 0)", "handoff: switch sent, watching player 1",
              "turn banner: PLAYER 2'S TURN (player 1)", "index 3 flags 0", "player team=eTeam_Alien turns=1",
              "player team=eTeam_XCom turns=2"],
        "B": ["guest: leaving the Avenger now", "guest: reconnected, given player 1",
              "history received outside a mission: visualization of its frames turned off on this map",
              "loading the host's mission as a watcher:", "entering the mission as a watcher", "watching from frame",
              "index 2 flags 0", "first turn after joining: base load path ran, bLoadingSavedGame=False",
              "turn banner: YOUR TURN (player 1)", "handoff: switch sent, watching player 0",
              "turn banner: HOST'S TURN (player 0)"],
    }, forbid={"A": ["alien=0 lost="], "B": ["Accessed None 'PRES'"]})


def test_missionend(play):
    # the host wins the mission once the guest watches it (its second "CoopLoaded") and clicks through the
    # mission end; it closes the connection for the return, reopens it on the Avenger and sends the campaign;
    # the guest leaves the mission map for the main menu, reconnects and enters the Avenger with it. After the
    # loot screen the host plays the first mission's 98 s movie (CIN_TP_WelcomeResistance), which blocks its
    # game; the guest's connection outlasts it (InitialConnectTimeout 180 s in the mod's XComEngine.ini). The
    # scenario keeps its cutscenes for that movie.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200, cutscenes=True))
    # the engine logs the movie's played and full length; a skipped movie would leave the timeout check untested
    played = [float(s) for s in re.findall(r"Movie Finished Event: CIN_TP_WelcomeResistance, ([\d.]+),",
                                           result.logs["A"])]
    result.check({
        "A": ["host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "host: back on the Avenger; the server reopens in 5 s",
              "host: back on the Avenger: server reopened; waiting for guests [1]",
              "host: guests back [1] of [1] : sending the campaign",
              "guests have the campaign: telling them to enter the Avenger"],
        "B": ["the host is going back to the Avenger; the connection closes until it is there",
              "guest: leaving the mission map now", "guest: reconnected, given player 1"],
    }, forbid={"B": ["Accessed None 'PRES'", "Connection timed out after"]},
        also=[] if any(p >= 90 for p in played) else
        [f"host did not play CIN_TP_WelcomeResistance in full (played {played} s)"])


def test_mission_guestends(play):
    # the mission ends on the guest's turn (@winmission on the guest: what the map's scripts do when the guest's
    # soldiers complete the objective or kill the last enemy). The guest hands its frames, the end among them,
    # to the host; the host runs the mission end as if it had ended there, and both go back to the Avenger as
    # in test_missionend.
    play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@winmission", "1|@waitstrategy", "1|@waitfp 600",
                      "1|@histinfo"],
    }, timeout=1200)).check({
        "A": ["mission ended on player 1's turn: running its end here",
              "host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "guests have the campaign: telling them to enter the Avenger"],
        "B": ["mission ended on this machine's turn: frames sent to the host",
              "guest: leaving the mission map now", "guest: reconnected, given player 1"],
    }, forbid={"B": ["Accessed None 'PRES'", "UICombatLose_0", "EndTacticalGame: Start of Begin Block"]})
