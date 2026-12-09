"""Forced missions and the campaign's end on the guest's clock: A hosts a cheat-start campaign, B joins as guest 1
and runs the Geoscape after the host's @grant (the player in control runs the clock; the other copy watches).

The Geoscape that runs the clock raises the forced missions: a covert action's Chosen ambush, a UFO that catches
the Avenger, a Chosen's attack on the Avenger. Only the host builds a mission, so a popup raised on the guest goes
to the host with control, the host launches it with the game's own squad rules, and both play it. A doom loss run
by the guest's clock ends the campaign on both copies, each with its end screens.
"""
import re

import pytest

from coopkit.runner import Scenario
from tests.test_endgame import ENDS_PAUSED, rejoin_problems
from tests.test_strategy import GUEST, HOST, launch_paused

# two soldiers per player in the squad: the soldiers the covert action and Squad Select take
TAGGED = ["1|@squad 4", "1|@tagsquad"]
# the host and the guest each play their first turn; then the host wins and both are back on the Avenger with
# the same campaign (@syncfp / @waitsynced survive the guest's reconnects). The guest ends every further turn it gets
# until then (@passturns): the game passes over a group none of whose soldiers can act, which gives the host its turn
# a round later.
HOST_ROUND = ["1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 1",
              "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@markloaded", "1|@winmission", "1|@waitpostmission",
              "1|@waitloadedsince 1", "2|@dismiss", "1|@syncfp", "1|@histinfo"]
GUEST_ROUND = ["1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@passturns", "1|@waitstrategy", "1|@waitsynced",
               "1|@histinfo"]
MISSION_TIMEOUT = 1500
# @covert: the staffed soldiers' owners and unit IDs, in slot order
COVERT = re.compile(r"covert id=\d+ \S+ slots=\d+ owners=\[([-\d,]*)\] units=\[([\d,]*)\]")
# the guest's copy must not show the forced mission or build a mission itself
GUEST_FORBID = ["holdclock screen UIMission", "holdclock screen UIUFOAttack", "holdclock screen UISquadSelect",
                "guest closed UISquadSelect", "OnPreMission on a guest", "Accessed None 'PRES'"]


def test_ambush_guestclock(play):
    # the host staffs a covert action with one soldier of each player and gives control to the guest; the
    # action ends on the guest's clock and is ambushed. The ambush goes to the host, which launches it with the
    # covert action's soldiers: the guest's soldier is in the guest's group and the guest plays its turn
    result = play(Scenario({
        "A": HOST + TAGGED + ["1|MeetAllChosen 1", "1|MeetAllFactions 1", "1|RefreshCovertActions", "1|@covert ambush", "1|@grant",
                              "1|@waitgeoscreen UIMission_ChosenAmbush 420", "2|@forcedlaunch"] + HOST_ROUND
             + ["1|@covertstate"],
        "B": GUEST + ["1|@waitbaton", "1|@holdclock 300"] + GUEST_ROUND + ["1|@covertstate"],
    }, timeout=MISSION_TIMEOUT))
    states = {key: [line for line in result.logs[key].splitlines() if "CoopClock: covertstate" in line][-2:]
              for key in ("A", "B")}
    also = [] if states["A"] and [s[s.find("covertstate"):] for s in states["A"]] == \
        [s[s.find("covertstate"):] for s in states["B"]] else [f"covert action state differs: {states}"]
    covert = COVERT.search(result.logs["A"])
    guest_units = [unit for owner, unit in zip(covert[1].split(","), covert[2].split(",")) if owner == "1"] if covert else []
    if not guest_units:
        also.append(f"no guest soldier on the covert action: {covert[0] if covert else 'no @covert line'}")
    also += [f"the guest's covert soldier {unit} is not in the guest's group on the mission" for unit in guest_units
             if not re.search(rf"group team=eTeam_XCom prio=\d+ members=[^\n]* {unit}/1 [^\n]*runBy=1", result.logs["A"])]
    if not any(e["wait"] == "MyTurn" and e["result"] == "met" for e in result.events("B", "wait")):
        also.append("the guest got no turn on the ambush")
    result.check({
        "A": ["ambushAvailable=true", "host: forced mission XComGameState_MissionSiteChosenAmbush",
              "guests at launch: [1] single=true", "winmission mission="],
        "B": ["guest: forced mission", "holdclock: control left this copy", "loading the host's mission as a watcher:"],
    }, forbid={"A": ["alien=0 lost=", "covert: no covert action"], "B": GUEST_FORBID}, also=also)


@pytest.mark.parametrize("kind", ["ufo", "chosen"])
def test_avengerattack_guestclock(play, kind):
    # the guest in control makes the attack happen on its clock: a UFO that intercepts at once (SpawnUFO's
    # bForceAttack) or a Chosen's attack on the Avenger (the HQ cheat a Chosen's monthly action matches). The
    # defense goes to the host, whose Squad Select launches it once the squad has lined up: an alert over Squad
    # Select (eAlert_SparkSquadSelectInfo) holds the lineup, and a launch before it loaded no mission. Squad Select's
    # Launch leaves the Avenger after the world's pause, under the defense's loading movie (launch_paused)
    setup = {"ufo": ["2|SpawnUFO 1"], "chosen": ["1|MeetAllChosen 1", "2|@chosenassault"]}[kind]
    screen = {"ufo": "UIUFOAttack", "chosen": "UIMission_ChosenAvengerAssault"}[kind]
    site = {"ufo": "XComGameState_MissionSiteAvengerDefense", "chosen": "XComGameState_MissionSiteChosenAssault"}[kind]
    source = {"ufo": "MissionSource_AvengerDefense", "chosen": "MissionSource_ChosenAvengerAssault"}[kind]
    result = play(Scenario({
        "A": HOST + TAGGED + ["1|@grant", f"1|@waitgeoscreen {screen} 420", "2|@forcedlaunch",
                              "1|@waitgeoscreen UISquadSelect 60", "1|@waitlineup 60", "2|@launchsquad"]
             + HOST_ROUND,
        "B": GUEST + ["1|@waitbaton", "1|@geoscape"] + setup + ["1|@holdclock 300"] + GUEST_ROUND,
    }, timeout=MISSION_TIMEOUT))
    result.check({
        "A": [f"host: forced mission {site}", "launchsquad squad=", "guests at launch: [1] single=true",
              "winmission mission="],
        "B": ["guest: forced mission", "holdclock: control left this copy", "loading the host's mission as a watcher:"],
    }, forbid={"A": ["alien=0 lost=", "alienVictory=true"], "B": GUEST_FORBID}, match={"A": launch_paused(source)})


def test_doomloss_guestclock(play):
    # the guest in control runs the doom timer's loss action on its Geoscape. The loss goes to the host, which runs
    # it and opens its end screens; the host skips its loss movie (test_mission.test_missionend keeps a movie the
    # guest's connection outlasts). The lost campaign reaches the guest's Geoscape as a merged frame, without a
    # reconnect, and each copy plays the end sequence (stats, credits, main menu); the guest does not reconnect when its
    # connection closes after its credits' Back either. B's first fingerprint is the campaign before the loss; the
    # barrier after the loss (@sendfp / @waitfp) gives the one the runner compares.
    result = play(Scenario({
        "A": HOST + ["1|@syncfp", "1|@grant", "1|@waitcampaignover 300", "1|@victory",
                     "1|@waitgeoscreen UIEndGameStats 120", "1|@sendfp", "1|@histinfo", "2|@finale"],
        "B": GUEST + ["1|@waitsynced", "1|@waitbaton", "1|@histinfo", "1|@geoscape", "3|@doomloss",
                      "1|@waitcampaignover 300", "1|@waitfp", "1|@histinfo", "1|@finale"],
    }, timeout=1500))
    shots = result.shots
    end = ["finale: end-game stats won=false", "finale: credits gameOver=true", "finale: credits Back",
           "finale: on the main menu after the credits won=false"]
    log = result.logs["B"]
    also = rejoin_problems(log)
    if "lost the host" in log.split("guest: the campaign is over")[0]:
        also.append("guest before its end screens opened: lost the host")
    if len(shots) < 4:
        also.append(f"screenshots {shots}, expected the stats and the credits of both copies")
    result.check({"A": ["host: the campaign is lost on player 1's clock", "victory xcomVictory=false alienVictory=true"] + end,
                  "B": ["guest: this copy's clock lost the campaign", "guest: the campaign is over (xcomVictory=false)"] + end},
                 forbid={"B": ["Accessed None 'PRES'", "Movie Started Event: CIN_Loss"]},
                 match=ENDS_PAUSED, also=also)
