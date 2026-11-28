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
# a saved campaign (coopkit.fixtures) that its host loads and hosts again by itself (tests/test_soak.py::test_fixture_join)
FIXTURE_HOST = ["1|@port {port}", "2|@loadfile {fixture}", "1|@waitstrategy", "1|@histinfo", "1|@waitguests 1"]
FIXTURE_START = dict(fixtures={"A": "soak4"},
                     start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")})
# the golden path's first story objectives in the order they start (X2StrategyElement_DefaultObjectives)
CHAIN = ["T1_M1_AlienBiotech", "T1_M1_AutopsyACaptain", "T1_M2_HackACaptain", "T1_M2_S3_SKULLJACKCaptain",
         "T1_M3_KillCodex", "T1_M3_S0_RecoverCodexBrain"]
N, I, C = "not_started", "in_progress", "complete"
OBJSTATE = re.compile(r"CoopObjective: objstate (\S+)")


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
    # game; the guest's connection times out meanwhile and it joins again once the movie is over.
    play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200)).check({
        "A": ["host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "host: back on the Avenger; the server reopens in 5 s",
              "host: back on the Avenger: server reopened; waiting for guests [1]",
              "host: guests back [1] of [1] : sending the campaign",
              "guests have the campaign: telling them to enter the Avenger"],
        "B": ["the host is going back to the Avenger; the connection closes until it is there",
              "guest: leaving the mission map now", "guest: reconnected, given player 1"],
    }, forbid={"B": ["Accessed None 'PRES'"]})


def test_mission_guestends(play):
    # the mission ends on the guest's turn (the EndBattle cheat on the guest: what the map's scripts do when the
    # guest's soldiers complete the objective or kill the last enemy). The guest hands its frames, the end
    # among them, to the host; the host runs the mission end as if it had ended there, and both go back to the
    # Avenger as in test_missionend.
    play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|EndBattle true", "1|@waitstrategy", "1|@waitfp 600",
                      "1|@histinfo"],
    }, timeout=1200)).check({
        "A": ["mission ended on player 1's turn: running its end here",
              "host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "guests have the campaign: telling them to enter the Avenger"],
        "B": ["mission ended on this machine's turn: frames sent to the host",
              "guest: leaving the mission map now", "guest: reconnected, given player 1"],
    }, forbid={"B": ["Accessed None 'PRES'", "UICombatLose_0", "EndTacticalGame: Start of Begin Block"]})


def test_story_objectives(play):
    # The golden path's first story objectives, completed by the guest's machine and then by the host's. Alien
    # Biotech and the officer autopsy complete on 'ResearchCompleted' (GiveTech fires it as a finished project
    # does); completing one starts the next on the machine that completed it. The guest, holding the baton,
    # researches Alien Biotech; the host takes the baton back and researches the autopsy, which starts
    # T1_M2_HackACaptain. The guest, holding the baton again, completes its first two steps (Proving Ground and
    # the Skulljack build, by cheat) and researches the Skulljack, which starts the Skulljack step
    # T1_M2_S3_SKULLJACKCaptain. In the host's mission, a guest's soldier skulljacks an ADVENT captain: the
    # ability raises 'HackedACaptain' as it builds its frame on the guest (X2Ability_DefaultAbilitySet.
    # HackAbility_FillOutGameState), which completes the step and with it T1_M2_HackACaptain, and starts
    # T1_M3_KillCodex on the guest. The host then completes the Codex kill in its turn (by cheat), which starts
    # T1_M3_S0_RecoverCodexBrain on the host; its listener on 'PostMissionLoot' has to outlast the guest's next
    # turn, whose partial history brings the guest's listeners.
    # Fixture soak4: past the first mission (no first-mission movie), Alien Biotech not researched. The story
    # movies of the autopsy objective (CIN_Welcome_Labs_Part2, 90 s) and the Codex kill are marked played.
    obj = "@objstate " + " ".join(CHAIN)
    result = play(Scenario({
        "A": FIXTURE_HOST[:-1] + ["1|@skipnarratives T1_M1_AutopsyACaptain T1_M3_KillCodex", "1|@waitguests 1",
                                  "1|" + obj, "1|@grant", "1|@waitfp", "1|" + obj, "1|@objlisteners",
                                  "1|@batonreq", "1|@waitbaton", "1|GiveTech AutopsyAdventOfficer", "3|" + obj,
                                  "1|@objlisteners", "1|@sendfp", "1|@grant", "1|@waitfp", "1|" + obj,
                                  "1|@objlisteners", "1|@batonreq", "1|@waitbaton"] + SQUAD + [
                                  "2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@markloaded",
                                  "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 1",
                                  "1|@dropunit AdvCaptainM1 alien 3", "1|SkipAI", "2|@endturn", "1|@waitmyturn",
                                  "1|" + obj, "1|@objlisteners", "1|ForceCompleteObjective T1_M3_KillCodex",
                                  "2|@endturn", "1|@waitmyturn", "1|@objlisteners", "1|@markloaded", "1|@winmission",
                                  "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss", "1|@syncfp",
                                  "1|@histinfo", "1|" + obj, "1|@objlisteners"],
        "B": GUEST + ["1|@waitbaton", "1|GiveTech AlienBiotech", "3|" + obj, "1|@objlisteners", "1|@sendfp",
                      "1|@waitfp", "1|" + obj, "1|@waitbaton", "1|ForceCompleteObjective T1_M2_S1_BuildProvingGrounds",
                      "1|ForceCompleteObjective T1_M2_S2_BuildSKULLJACK", "1|GiveTech Skulljack", "3|" + obj,
                      "1|@objlisteners", "1|@sendfp", "1|@waittactical", "1|@waitmyturn",
                      "1|@useability owner:1 SKULLJACKAbility newest:AdvCaptainM1", "3|@hackscreen", "3|@hackscreen",
                      "1|" + obj, "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@waitstrategy", "1|@waitsynced",
                      "1|@histinfo", "1|" + obj, "1|@objlisteners"],
    }, timeout=1800, **FIXTURE_START))
    phases = {
        "fixture": [I, N, N, N, N, N],
        "after the guest's Alien Biotech": [C, I, N, N, N, N],
        "after the host's officer autopsy": [C, C, I, N, N, N],
        "after the guest's Skulljack build": [C, C, I, I, N, N],
        "in the mission after the guest's Skulljack": [C, C, C, C, I, N],
        "back on the Avenger": [C, C, C, C, C, I],
    }
    order = {"A": list(phases), "B": list(phases)[1:]}
    also = []
    for tag, labels in order.items():
        got = OBJSTATE.findall(result.logs[tag])
        for n, label in enumerate(labels):
            want = [f"{name}={state}" for name, state in zip(CHAIN, phases[label])]
            if got[n * len(CHAIN):(n + 1) * len(CHAIN)] != want:
                also.append(f"{tag} {label}: objectives {got[n * len(CHAIN):(n + 1) * len(CHAIN)]}, expected {want}")
    result.check({
        "A": ["objlisteners T1_M1_AutopsyACaptain ResearchCompleted registered=true",
              "objlisteners T1_M2_S3_SKULLJACKCaptain HackedACaptain registered=true",
              "objlisteners T1_M3_KillCodex KilledACodex registered=true",
              "objlisteners T1_M3_S0_RecoverCodexBrain PostMissionLoot registered=true"],
        "B": ["objlisteners T1_M1_AutopsyACaptain ResearchCompleted registered=true",
              "objlisteners T1_M3_S0_RecoverCodexBrain PostMissionLoot registered=true"],
    }, forbid={"A": ["registered=false"], "B": ["Accessed None 'PRES'", "registered=false"]},
        match={"B": [r"useability SKULLJACKAbility source=\d+ .*submitted=true"]}, also=also)
