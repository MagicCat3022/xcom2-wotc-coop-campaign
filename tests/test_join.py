"""Joining a co-op campaign with two copies: A hosts, B joins as guest 1. And the main menu a player sees."""
import re

import pytest

from coopkit.lab import BASE_PORT, PORT_STEP
from coopkit.runner import Scenario
from tests.test_mission import LAUNCH, NAME_STEP, span_problems
from tests.test_strategy import GUEST, HOST, PER_PLAYER, shot_problems


def test_join(play):
    # the guest, which remembers no host (a run starts with none: game.prepare), asks for no slot and gets slot 1; the
    # host compares mod lists (on by default) before it sends the campaign, at once since no other join is under way
    # (the mod check and a fast tick: within 1.5 s of the slot, not the 4.2 s median of 986 joins with the fixed 3 s
    # wait); the guest enters the Avenger as mirror; chat goes both ways
    result = play(Scenario({
        "A": HOST + ["1|@say hello from the host", "3|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@say hello from player 2", "1|@waitfp", "1|@histinfo"],
    }))
    result.check({
        "A": ["partner joined: player slot 1 (wanted 0)", "checking mods before sending the campaign",
              "peer says lists match=true", "mods match: sending the campaign history now",
              "chat Player 2: hello from player 2", "chat line shown in CoopChatWindow"],
        "B": ["the host gave us player slot 1", "compare received=", "match=true", "entering Avenger as mirror",
              "chat Host: hello from the host", "in sync", "chat line shown in CoopChatWindow"],
    }, also=span_problems("A", result.logs.get("A", ""), "partner joined: player slot",
                          "host: the campaign history goes out now", 1.5))


# A new campaign from the main menu with the tutorial checkbox on or off, up to its first mission won with SimCombat,
# and the line the mission's wait logs. Without the tutorial the difficulty screen's Start opens the Ironman choice
# (Start without Ironman). The tutorial waits for the player's first input; Gatecrasher's drop-ship briefing waits for
# a key, and SimCombat waits for XCom's first turn: SimCombat while the game still builds the mission crashes the game.
NEW_GAME = {
    "on": (["2|@newgame tutorial", "2|@clickui difficultyLaunchButton", "2|@clickui narrativeLaunchButton",
            "1|@waittactical", "1|@waittutorial", "1|SimCombat"], "waittutorial: the tutorial waits for the player"),
    "off": (["2|@newgame notutorial", "2|@clickui difficultyLaunchButton", "2|@clickui ironmanLaunchButton",
             "2|@clickui narrativeLaunchButton", "1|@waittactical", "1|@missionstart", "1|@waitmyturn",
             "1|SimCombat"], "missionstart: map loaded, leaving the drop-ship briefing"),
}


@pytest.mark.parametrize("tutorial", ["on", "off"])
def test_tutorial_host(play, tutorial):
    # A campaign started as a player starts one: the main menu's difficulty screen with the tutorial on or off, and
    # its first mission won. On the Avenger the host hosts co-op, a guest joins, and the host enters the Power Core
    # (with the tutorial, its next step: it completes the tutorial's first objective). The guest compares fingerprints
    # on each batch ("in sync"), and a host that changes nothing after the join sends none.
    steps, waited = NEW_GAME[tutorial]
    play(Scenario({
        # the first return to the Avenger runs its narratives and alerts for some 30 s, with no state marking the end
        "A": steps + ["1|@waitpostmission", "30|@screens", "1|@hostcoop {port}", PER_PLAYER, "1|@waitconn 900", "1|@waitloaded 1",
                      # the Power Core's tutorial objective completes in frames some seconds after the entry
                      "2|@facility PowerCore", "5|@sendfp", "1|@histinfo", "1|@screens"],
        "B": GUEST + ["1|@waitfp", "1|@histinfo"],
    }, start_after={"B": ("A", "host: hosting for direct IP on port")}, timeout=2400)).check({
        "A": [f"newgame: the difficulty screen at Veteran, tutorial {tutorial}", waited,
              "partner joined: player slot 1 (wanted", "mods match: sending the campaign history",
              "facility PowerCore opened"],
        "B": ["the host gave us player slot 1", "entering Avenger as mirror", "in sync"],
    })


# the host's line when the XCom turn whose begin splits the squad waits for player 1 (CoopTacticalRuleset.StartHoldLook)
SPLIT_HOLD_WAITS = "start hold: the squad split's turn waits for player 1: "


def test_firstmission_coop(play):
    # A campaign started as a co-op one: the main menu's new campaign screen with the "Co-op campaign" box ticked
    # (@coopbox clicks its row as a mouse does). The first mission (Gatecrasher) hosts by itself at its first unit
    # actions (CoopTacticalRuleset, CoopLink.HostFirstMission) and opens the hosting dialog (the one look at the
    # address: the co-op panel is not drawn in a mission). B joins the running mission as a watcher on a slow PC: the
    # runner freezes its game for 40 s as it starts to load the mission, and the host ends turn 1 while B loads. The
    # next XCom turn waits for B until it watches the mission (CoopTacticalRuleset.StartHoldKind, the user's decision
    # Q167), and at its begin the squad's soldiers (all unowned) go round the players, host first (CoopSquadSplit), and
    # each machine shows who plays whom. B moves one of its soldiers. Then each player opens the co-op screen from the
    # pause
    # menu's Co-op item, A with a click, B with Enter on the selected item: the host's lobby lists both players with
    # their soldiers and opens the hosting dialog through its ADDRESS AND MISSION TURNS row; the guest's lists both and
    # has no actions. The screenshots show the box, the hosting dialog, the host's notice, B's move, the pause menu's
    # Co-op item and both lobbies (B's own notice is gone by its turn: its log says it showed);
    # open them, since the drawn log cannot tell where a row or a dialog stands.
    # Checks: 1. the box ticks and arms the request; 2. the first mission hosts and opens the dialog; 3. a guest joins
    # the running mission; 4. the squad splits once, in the host's second turn, which waited for B loading: B's
    # soldiers are among it (break: the turn begins while B loads, and B gets its soldiers a turn later, run
    # 20261209-130037-test_firstmission_restart-dssjohtd), and both machines get the notice; 5. the guest's soldier
    # moves; 6. the pause menu has the Co-op item; the host's co-op
    # screen has a row per player, its own "hosting", B's with B's soldiers, and opens the hosting dialog; 7. Enter on
    # the selected Co-op item opens the co-op screen, the key taken before the menu's own Enter
    # (CoopPauseHook.OnRawKey), and the guest's co-op screen has no actions. Per-player turns (PER_PLAYER): shared turns
    # are the default.
    steps = list(NEW_GAME["off"][0][:-1])    # without SimCombat: the mission is played
    steps[1:1] = [PER_PLAYER, "3|@coopbox", "1|@shot"]
    result = play(Scenario({
        "A": [NAME_STEP["A"], "1|@port {port}"] + steps
        + ["1|@shot", "1|@closescreen CoopHostScreen",
           "1|@waitline is loading the mission (", "2|@endturn", "1|@waitmyturn", "1|@groups", "1|@owned 0", "1|@owned 1",
           "2|@shot",
           "1|@endturn", "1|@waitmyturn", "1|@pausemenu", "2|@shot", "1|@pausepick Co-op", "2|@shot",
           "1|@coopaction dialog", "2|@shot", "1|@closescreen UIPauseMenu", "1|@histinfo"],
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@groups", "1|@owned 1", "1|@move owner:1 4", "2|@shot", "3|@endturn",
              "1|@pausemenu", "1|@pausekey Enter Co-op", "2|@shot", "1|@closescreen UIPauseMenu", "1|@histinfo"],
    }, start_after={"B": ("A", "host: hosting for direct IP on port")}, apart=("B",),
        freezes=[("B", "B", "loading the host's mission as a watcher:", 40)], timeout=2400))
    print(f"screenshots: {result.shots}")
    a = result.logs.get("A", "")
    waits, watching = a.find(SPLIT_HOLD_WAITS + "connected, it loads the map"), a.find("player 1 watches the mission")
    split, ended = a.find(" soldiers between 2 players"), a.find("start hold: ends after", max(waits, 0))
    order = [] if 0 <= waits < watching < ended < split else [
        f"A: the split's turn waited for B at {waits}, B watched at {watching}, the hold ended at {ended}, the split at {split}"]
    result.check({
        "A": ["newgame: the difficulty screen at Veteran, tutorial off", "new campaign: co-op box placed at",
              "coopbox: clicked, ticked=true", "new campaign: co-op box ticked",
              "new campaign: started with the co-op box ticked, it hosts in the first mission",
              "host: the co-op box was ticked: hosting in the first mission", "host: this campaign is now a co-op campaign",
              "host: hosting for direct IP on port", "host dialog: address",
              "host: hosting dialog opened in the mission",
              "player 1 joined the running mission", "mission history sent to guests", SPLIT_HOLD_WAITS,
              "start hold: player 1 no longer holds the squad split's turn after", " soldiers between 2 players",
              "owned 0 xcom=", "owned 1 xcom=",
              "regroup unit=", "pause menu: Co-op item added at", "shot: drawn CoopPauseItem on UIPauseMenu: Co-op",
              "pause menu: Co-op picked", "co-op screen: opened, host view",
              "shot: drawn CoopLobbyTitle on CoopLobbyScreen: CO-OP / You host this campaign.",
              "coopaction dialog clicked", "co-op screen: action dialog"],
        "B": ["the host gave us player slot 1", "loading the host's mission as a watcher:", "entering the mission as a watcher",
              "turn banner: YOUR TURN (player 1)", "toast shown: Squad split: Ann plays",
              "raw handler took press=true release=true", "pause menu: the Co-op item took Enter", "pause menu: Co-op picked",
              "co-op screen: opened, guest view", "co-op screen actions: none"],
    }, forbid={"A": ["coopbox: no visible co-op row", "co-op box skipped", "Accessed None 'PRES'"],
               "B": ["Accessed None 'PRES'", "co-op screen: action"]},
       match={"A": [r"owned 1 xcom=[1-9]", r"co-op screen row: HOST \S+ \(you\): hosting - \S",
                    r"co-op screen row: P2 \S+: (playing|watching) - \S",
                    r"co-op screen actions: .*dialog(?!, logs)",
                    r"shot: drawn CoopLobbyPlayer1 on CoopLobbyScreen: \S+ \| (playing|watching)"],
              "B": [r"co-op screen row: HOST \S+: ", r"co-op screen row: P2 \S+ \(you\): connected - \S",
                    r"shot: drawn CoopLobbyTitle on CoopLobbyScreen: CO-OP / You play in \S+'s campaign\."]}, also=order)
    assert result.logs["A"].count(" soldiers between 2 players") == 1, "the squad split more than once"


def test_firstmission_coop_shared(play):
    # test_firstmission_coop with shared turns, the default (no @turnmode step): the mission becomes a co-op one at its
    # first unit actions, after the ruleset began play, and its shared turn still runs the token. A takes the token and
    # ends the first turn (B has no soldier yet) with no wait for B to watch the mission: the second turn begins once B
    # watches it, and at its begin the squad splits and B moves one of its soldiers.
    # Checks: 1. the first shared turn ends with every player ready; 2. the squad splits once; 3. B gets the token and
    # its soldier moves; 4. the shared-turn timers start once the mission becomes a co-op one (v0.2.8 candidate: they
    # ran only in a mission that started as one, and no token went out); 5. with no turn mode set, the mission that
    # becomes a co-op one runs shared turns.
    steps = list(NEW_GAME["off"][0][:-1])
    steps[1:1] = ["3|@coopbox"]
    result = play(Scenario({
        "A": [NAME_STEP["A"], "1|@port {port}"] + steps
        + ["1|@closescreen CoopHostScreen", "1|@waitloaded 1", "1|@waitshared", "1|@sharedready",
           "1|@waitturn 2", "1|@waitshared", "1|@owned 0", "1|@owned 1", "1|@sharedstate",
           "1|@tokenrequest", "1|@waittoken", "1|@sharedready", "1|@histinfo"],
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitturn 2", "1|@waitshared",
              "1|@tokenrequest", "1|@waittoken", "1|@move owner:1 4", "1|@waitshared", "1|@histinfo"],
    }, start_after={"B": ("A", "host: hosting for direct IP on port")}, apart=("B",), timeout=2400))
    result.check({
        "A": ["host: hosting dialog opened in the mission", "co-op timers started (shared-turn token, hang log):",
              "turn mode of this mission: shared (the mission becomes a co-op one)",
              "player 1 joined the running mission", "shared turn: every player is ready: the host ends the XCOM turn",
              " soldiers between 2 players", "token granted to player 1"],
        "B": ["entering the mission as a watcher", "toast shown: Squad split: Ann plays"],
    }, forbid={"A": ["Accessed None 'PRES'"], "B": ["Accessed None 'PRES'"]},
       match={"B": [r"move unit=\d+ owner=1 .* submitted=true"]})
    assert result.logs["A"].count(" soldiers between 2 players") == 1, "the squad split more than once"


# the line CoopLink.ForgetCampaign logs at each new campaign; the main menu's own start states log it too (twice at a
# game's start, run 20261206-011602-test_firstmission_restart)
NEW_CAMPAIGN_FORGETS = "new campaign: the co-op state of the game played before is gone"
# a campaign started with the co-op box ticked forgets the one before right before it starts: no other "new campaign:"
# line comes between (the skips of the intro movies do)
COOPBOX_FORGETS = (re.escape(NEW_CAMPAIGN_FORGETS) + r"[^\r\n]*\r*\n(?:(?![^\r\n]*new campaign:)[^\r\n]*\r*\n)*"
                   r"[^\r\n]*new campaign: started with the co-op box ticked")
# the squad kismet counts at each mission start (0 on the mission rebuilt from a replay's frame)
SQUAD_REGISTERED = r"Kismet: +(\d+) : Units registered to XCOM squad list"


# the guest's screen stack after its click on Restart Mission: the pause menu, no question (UIDialogueBox); a test
# copy's debug red screen can sit above the menu
RESTART_NOT_ASKED = r"CoopHarness: screens (?:(?!UIDialogueBox)[^\r\n])*UIPauseMenu(?:(?!UIDialogueBox)[^\r\n])* baton="


def test_firstmission_restart(play):
    # test_firstmission_coop_shared up to B holding the token (the host ends the first turn with no wait for B to
    # watch the mission; the second turn, whose begin splits the squad, waits for B), then the host's Restart Mission
    # while it watches B's actions (live game 2026-12-05). The restart cuts the history back to the start state, but the
    # replay's history index stayed: the rebuilt mission synced its visualizers to a frame past the end (no XCOM unit
    # for kismet, every initiative passed over), and it ran solo, its co-op object dropped with the frames after the
    # start state. Then the host leaves for the main menu and starts another co-op campaign; B, still reconnecting,
    # joins its first mission. In the live game a reopen left pending by the restarted mission opened a second server
    # there, and the engine crashed when the guest connected.
    # Checks: 1. the restart leaves the replay first; 2. the rebuilt mission is a co-op one again and reopens the
    # server for B, which comes back; 3. kismet counts the squad; 4. the next campaign forgets the first one's state and
    # opens one server; B joins it, and no toast of the first campaign's players shows; 5. B's soldiers wait for it
    # from the reopen until it is back (v0.2.8 candidate: the rebuilt mission's load reset dropped that wait right after
    # the reopen began it, and B's return counted as a new join of the running mission); 6. B's own Restart Mission is
    # greyed out, and a click on it leaves the pause menu on top with no restart question over it (before v0.2.10 it
    # restarted B's mission alone); 7. the squad splits with B's soldiers among it in the second turn, so B gets the
    # token (run 20261209-130037-test_firstmission_restart-dssjohtd: B watched as that turn began and had no soldier).
    steps = list(NEW_GAME["off"][0][:-1])
    steps[1:1] = ["1|@turnmode shared", "3|@coopbox"]
    result = play(Scenario({
        "A": [NAME_STEP["A"], "1|@port {port}"] + steps
        + ["1|@closescreen CoopHostScreen", "1|@waitloaded 1", "1|@waitshared", "1|@sharedready",
           "1|@waitturn 2", "1|@waitshared", "1|@waitwatching", "2|@pausemenu", "1|@restartdialog", "1|@dialogok",
           "1|@waittactical", "1|@missionstart", "1|@waitloaded 2", "1|@waitshared", "1|@histinfo",
           # the main menu settles before the next campaign starts
           "1|@mainmenu", "5|@screens"] + steps
        + ["1|@closescreen CoopHostScreen", "1|@waitloaded 3", "1|@histinfo"],
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "2|@pausemenu",
              "1|@pausepick Restart Mission", "2|@screens", "1|@closescreen UIPauseMenu", "1|@waitturn 2", "1|@waitshared",
              "1|@tokenrequest", "1|@waittoken", "1|@waitmapchange", "1|@waittactical", "1|@waitshared", "1|@histinfo",
              "1|@waitmapchange", "1|@waittactical", "1|@histinfo"],
    }, start_after={"B": ("A", "host: hosting for direct IP on port")}, apart=("B",), timeout=3600))
    result.check({
        "A": ["replay: watching player 1 after the token grant", "set back to the newest frame; watching=true",
              " soldiers between 2 players",
              "host: Restart Mission: the server closes while the mission is built again",
              "new campaign: Restart Mission drops the co-op object of the first mission",
              "host: the first mission was restarted: a co-op campaign again, its server reopens for the guests at launch",
              "host: mission built, server reopened"],
        "B": ["pause menu: restart disabled on co-op client", "pausepick Restart Mission disabled=true",
              "the host is building the mission; the connection closes until its first turn"],
    }, forbid={"A": ["WARNING host: a server is open already", "Accessed None 'PRES'"], "B": ["Accessed None 'PRES'"]},
       match={"A": [SQUAD_REGISTERED], "B": [RESTART_NOT_ASKED]})
    host = result.logs["A"]
    squads = re.findall(SQUAD_REGISTERED, host)
    assert len(squads) >= 3 and "0" not in squads, f"a mission's kismet missed the squad: {squads}"
    assert len(re.findall(COOPBOX_FORGETS, host)) == 2, "each new campaign forgets the one before"
    assert host.count("host: hosting for direct IP on port") == 2, "the restarted first mission hosted again"
    second = host[host.rindex(NEW_CAMPAIGN_FORGETS):]
    assert second.count("host: server opened on port") == 1, "the second campaign opened more than one server"
    assert "left the campaign" not in second, "the second campaign showed a player of the first one leaving"
    assert result.logs["B"].count("entering the mission as a watcher") >= 3, "B missed a mission"
    restarted = host[host.index("host: Restart Mission: the server closes"):host.rindex(NEW_CAMPAIGN_FORGETS)]
    assert "player 1 has to load the mission" in restarted, "the reopen after the restart did not wait for B"
    assert "player 1 joined the running mission" not in restarted, "the wait for B was dropped before B was back"


# a mod the host lacks: the guest's mod list differs
EXTRA_MOD = "CoopDummyMod"


# the refusal line both copies log: the guest's extra mod after the colon
REFUSED_WITH_MOD = rf"(?m)mods differ.*: +\+{EXTRA_MOD}\r?$"


def test_joinmismatch(play):
    # a guest with an extra mod is refused in a running mission: the host never treats it as joined, sends it no
    # history and plays on; the guest disconnects (the Avenger's refusal is test_joinrefused_dialog's)
    host = HOST[:3] + [PER_PLAYER, "1|@squad 4", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH
    host += ["1|@waitmyturn", "1|@waitrefused", "2|@endturn", "1|@waitmyturn", "1|@histinfo"]
    result = play(Scenario(
        # the refused guest's disconnect ends some seconds after the refusal, before @netinfo logs the connections
        {"A": host, "B": GUEST[:1] + ["1|@waitrefused", "10|@netinfo"]},
        start_after={"B": ("A", "turn banner: YOUR TURN (player 0)")}, extra_mods={"B": [EXTRA_MOD]}, apart=("B",),
        timeout=900))
    result.check({
        "A": ["checking mods before sending the campaign", "peer says lists match=false",
              "join refused, partner's mods differ", "refused: its slot is free again"],
        "B": ["the host refused the join: mods differ:", "guest: dropped the dead connection to the host"],
    }, forbid={
        "A": ["mods match", "joined the running mission", "guests back", "history sent to guests"],
        "B": ["event ReceiveHistory", "entering Avenger"],
    }, match={"A": [REFUSED_WITH_MOD], "B": [REFUSED_WITH_MOD]})


def test_joinrefused_dialog(play):
    # A guest with an extra mod joins from the main menu and is refused on the Avenger: the joining screen opens at
    # the connection and ends with the refusal, so no join screen covers the refusal dialog. Checks, in one refusal
    # (the first four were test_joinmismatch[avenger]):
    # 1. the host compares the mod lists before it sends the campaign, and refuses the join with the guest's extra mod
    #    named ("mods differ ... +CoopDummyMod", on both copies); its slot is free again;
    # 2. the host never treats the guest as joined: it logs no "mods match", "joined the running mission" or
    #    "guests back", and a change it makes afterwards (GiveEngineer) sends the guest no history;
    # 3. the guest receives no history and never enters the Avenger;
    # 4. the guest drops the dead connection to the host;
    # 5. the dialog lists the guest's extra mod under "YOU HAVE, THE HOST LACKS" and not "THE HOST HAS, YOU LACK"
    #    (@shot logs the dialog and every screen it finds drawn), and no loading screen shows over it;
    # 6. the copy runs the Alien Hunters Community Highlander (coopkit.chl), so CHL raises no dialog of its own over the
    #    refusal (run 20261209-012359-test_joinrefused_dialog-nb8ny00f), and the mod's main menu check finds it.
    result = play(Scenario({
        "A": HOST[:3] + ["1|@waitrefused", "1|@waitguests 0", "1|GiveEngineer", "1|@histinfo"],
        "B": GUEST[:1] + ["1|@waitrefused", "3|@shot"],
    }, extra_mods={"B": [EXTRA_MOD]}, apart=("B",), timeout=900))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["checking mods before sending the campaign", "peer says lists match=false",
              "join refused, partner's mods differ", "refused: its slot is free again"],
        "B": ["the host refused the join: mods differ:", "guest: dropped the dead connection to the host",
              "Alien Hunters runs with its Community Highlander"],
    }, forbid={
        "A": ["mods match", "joined the running mission", "guests back", "history sent to guests"],
        "B": ["shot: shown CoopLoadingScreen", "THE HOST HAS, YOU LACK", "event ReceiveHistory", "entering Avenger",
              "Required packages were not loaded"],
    }, match={"A": [REFUSED_WITH_MOD],
              "B": [REFUSED_WITH_MOD,
                    r"shot: drawn CoopModsTitle on CoopModsScreen: MODS DO NOT MATCH",
                    r"shot: drawn CoopModsYouHaveLabel on CoopModsScreen: YOU HAVE, THE HOST LACKS",
                    rf"shot: drawn CoopModsYouHave0 on CoopModsScreen: {EXTRA_MOD}",
                    r"mission loading: begin \(connecting to 127\.0\.0\.1:\d+\)"]})


# the main menu's check of CHL's Alien Hunters component (CoopChl.Dlc2Missing) and its warning (CoopRequirements)
NO_COMPONENT = "Alien Hunters runs without its Community Highlander"
COMPONENT_WARNED = "main menu: warned that the Alien Hunters Community Highlander is missing; co-op still hosts and joins"
COMPONENT_DIALOG = r"shot: drawn DialogTitle on UIDialogueBox: Alien Hunters Community Highlander missing"
# two dialogs at most, each shot before it closes: the mod's warning, and CHL's own about the component, which CHL raises
# 1 s after the main menu opens until the copy has run the component once (its bEverHadDLC2HL). Either may come first:
# the dialog box keeps the shown one in front, and the mod's waits while CHL's has the focus.
MENU_DIALOGS = ["3|@shot", "1|@dialogok", "2|@shot", "1|@dialogok"]


def test_join_without_chl_component(play):
    # Both copies run Alien Hunters without CHL's component for it (Scenario.no_chl_component), as players who did not
    # install it. Co-op does not need it: each main menu finds it missing and shows the mod's warning once (@shot), and
    # the guest still joins the host (the mod lists match, since neither runs it) and enters the Avenger.
    result = play(Scenario({
        "A": MENU_DIALOGS + HOST + ["3|@sendfp", "1|@histinfo"],
        "B": MENU_DIALOGS + GUEST + ["1|@waitfp", "1|@histinfo"],
    }, no_chl_component=("A", "B")))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": [NO_COMPONENT, COMPONENT_WARNED, "partner joined: player slot 1", "mods match: sending the campaign history"],
        "B": [NO_COMPONENT, COMPONENT_WARNED, "the host gave us player slot 1", "entering Avenger as mirror", "in sync"],
    }, forbid={tag: ["co-op unavailable", "co-op refused to"] for tag in ("A", "B")},
        match={tag: [COMPONENT_DIALOG] for tag in ("A", "B")})


# nothing listens at this port of the lab machine: a join there gets no answer
NO_ANSWER_PORT = 7990
NO_ANSWER = f"127.0.0.1:{NO_ANSWER_PORT}"
# the main menu's JOIN CO-OP item, then Enter an address on the recent hosts screen of a copy that joined a host before
OPEN_ADDRESS_BOX = ["1|@clickui CoopJoinButton", "2|@clickui CoopJoinAddress"]
# a copy that joined no host before: JOIN CO-OP opens the address box itself (CoopMenu.OpenJoinDialog)
OPEN_FIRST_ADDRESS_BOX = ["1|@clickui CoopJoinButton"]


def test_join_noanswer(play):
    # A guest joins from the main menu's JOIN CO-OP item, which stays in the menu's bar when the menu builds its bar
    # again (@menurebuild). A host name in the address box opens a warning with an example, and the box opens again
    # with that text. The box's buttons read Cancel and Join (@shot) and take mouse clicks (@inputclick): Join with
    # that text opens the warning again, Cancel closes the box. An address nobody answers at shows the joining screen,
    # after 20 s with a hint, and its Cancel ends the attempts. With a give-up of 15 s, the next such join ends by
    # itself with a dialog. Then the guest joins the host through the same box. On the Avenger its Chat button opens
    # the chat window's input row (@shot), and Escape closes it (@chatclose).
    result = play(Scenario({
        "A": HOST + ["3|@sendfp", "1|@histinfo"],
        # the main menu's shell map and bar come up about 30 s after the start; the Join box needs the bar
        "B": ["30|@menurebuild", "8|@shot"] + OPEN_FIRST_ADDRESS_BOX
        + ["2|@inputaccept host.example.com", "2|@shot", "1|@dialogcancel", "2|@shot", "1|@inputclick 1",
           "2|@dialogcancel", "2|@inputclick 0"] + OPEN_FIRST_ADDRESS_BOX
        # the joining screen shows its hint after 20 s, what the second shot checks
        + [f"1|@inputaccept {NO_ANSWER}", "24|@shot", "1|@clickui CoopLoadingStop", "2|@shot",
           "1|@joinretryseconds 15"] + OPEN_FIRST_ADDRESS_BOX
        + [f"2|@inputaccept {NO_ANSWER}", "1|@waitdialog no answer from the host", "1|@shot", "1|@dialogcancel",
           "1|@joinretryseconds 300"] + OPEN_FIRST_ADDRESS_BOX
        + ["2|@inputaccept 127.0.0.1:{port}", "1|@waitstrategy", "3|@input KEY_H", "2|@shot",
           "1|@chatclose", "1|@waitfp", "1|@histinfo"],
    }, timeout=900))
    print(f"screenshots: {result.shots}")
    b = result.logs.get("B", "")
    loading = "shot: shown CoopLoadingScreen"
    also = shot_problems("B", b, [
        ([r"shot: drawn CoopJoinButton on \w+: JOIN CO-OP"], []),
        ([r"shot: drawn DialogTitle on UIDialogueBox: Host address",
          r"shot: drawn DialogText on UIDialogueBox: That is not an IP address\. Example: 192\.168\.1\.20:7778"], []),
        ([r"shot: drawn InputTitle on UIInputDialogue: Host address \(IP or IP:port\)",
          r"shot: drawn inputText on UIInputDialogue: host\.example\.com"], []),
        ([r"shot: drawn CoopLoadingStep\d on CoopLoadingScreen: \W*Contacting the host",
          r"shot: drawn CoopLoadingNoAnswer on CoopLoadingScreen: No answer yet\. Check the address\.",
          r"shot: drawn CoopLoadingStop on CoopLoadingScreen: Cancel"], []),
        ([], [loading]),
        ([r"shot: drawn DialogTitle on UIDialogueBox: Co-op: no answer from the host"], [loading]),
        ([r"shot: shown CoopChatWindow in the modal movie"], []),
    ])
    bad = "join: not an IPv4 address: host.example.com"
    if b.count(bad) != 2:
        also.append(f"B: {b.count(bad)} lines {bad!r}, not 2 (the box's Join button with its text)")
    # Cancel and the give-up each end the attempts: no attempt until the player joins again
    for stop in ("guest: stopped (the player cancelled the join)", "guest: stopped (no answer from the host)"):
        at = b.find(stop)
        rejoin = b.find("CoopMenu: join: connecting to", at)
        if at >= 0 and "CoopLink: guest: connecting to" in b[at:rejoin if rejoin >= 0 else len(b)]:
            also.append(f"B: a connection attempt after {stop!r}, before the next join")
    result.check({
        "A": ["mods match: sending the campaign history"],
        "B": ["main menu: JOIN CO-OP item added", bad, "inputclick 1 open=false title=Host address (IP or IP:port)",
              "inputclick 0 open=false title=Host address (IP or IP:port)",
              f"mission loading: begin (connecting to {NO_ANSWER})", "loading screen: Cancel pressed",
              "guest: stopped (the player cancelled the join): no more connection attempts",
              f"guest: gave up joining {NO_ANSWER} after 15 s",
              f"join: no answer dialog: The host at {NO_ANSWER} did not answer in 0:15. Check the address, the port "
              "forward, or Tailscale, then join again.",
              "guest: stopped (no answer from the host): no more connection attempts", "entering Avenger as mirror",
              "chat input opened", "chatclose press=true release=false open=false"],
    }, also=also)


def test_join_lost_handshake(play):
    # The packet with the host's first answer to the guest's hello is lost (Scenario.lost_handshake). The host starts
    # each later packet with the connection's key, which the guest has only from that answer: the guest drops them all,
    # the host drops the guest's packets, which carry no key, and neither times out (run
    # 20261208-031943-test_shared_link_loss[AB5]: 5% loss, no join in 180 s). After CoopLink.ConnectAnswerSeconds the
    # guest makes one new attempt, joins with it and gets the campaign.
    result = play(Scenario({
        "A": HOST + ["1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitfp", "1|@histinfo"],
    }, lost_handshake=("A",)))
    lost = "lost handshake: conn="
    net = result.net("A")
    again = "guest: the host did not answer the connection attempt in"
    count = result.logs.get("B", "").count(again)
    result.check({"B": ["guest: playing as player 1", "entering Avenger as mirror"]},
                 also=([] if lost in net else [f"A: no {lost!r} line in heap\\A\\*.net: no packet was lost"])
                 + ([] if count == 1 else [f"B: {count} lines {again!r}, not 1"]))


def test_player_menu(play):
    # A copy started as Steam starts the game (Scenario.player_menu) shows the main menu players see, UIFinalShell, with
    # JOIN CO-OP in its bar, also after the menu builds its bar again (@menurebuild). With a server open (@host), the
    # menu's status line names it (@shot: the line sits above the menu's buttons). A new campaign starts from the menu,
    # and @shot closes the red screens over the Avenger. The copy stays in the campaign: an exit to the main menu loads
    # a random shell map, and run 20261201-152400 crashed (0xC0000005) while it loaded XPACK_Shell_AC_Lost.
    result = play(Scenario({"A": ["30|@menurebuild", "1|@host {port}", "8|@shot", "2|@newcampaign", "1|@waitstrategy",
                                  "1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens", "1|@closescreen UIAlert",
                                  "2|@shot", "1|@histinfo"]},
                           player_menu=True, timeout=600))
    print(f"screenshots: {result.shots}")
    result.check({"A": ["menurebuild: the main menu's bar is built again", "campaign created frames="]},
                 also=shot_problems("A", result.logs.get("A", ""), [
                     ([r"shot: drawn CoopJoinButton on UIFinalShell: JOIN CO-OP",
                       r"shot: drawn CoopStatusText on UIFinalShell: Co-op: hosting on port \d+ - waiting for players"],
                      []),
                     ([r"shot: screens .*UIAvengerHUD\(shown\)"], ["UIRedScreen(shown)"]),
                 ]))


def test_joinmismatch_mixed(play):
    # Two guests join together: B with the host's mods, C with an extra mod. C answers the host's mod list 60 s late
    # (@answerdelay), and B starts once C has its slot, so C's check still runs when B's campaign is due. Every
    # history reaches every connection: the host sends the campaign once C is refused and gone. C gets no history;
    # B gets the campaign once. Each guest asks for its own slot (@remember, three players).
    result = play(Scenario({
        "A": HOST[:3] + ["0.01|@players 3", "1|@waitrefused", "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
        "B": ["1|@remember 127.0.0.1 {port} 1"] + GUEST + ["1|@waitfp", "1|@histinfo"],
        # the refused guest's disconnect ends some seconds after the refusal, before @netinfo logs the connections
        "C": ["1|@answerdelay 60", "1|@remember 127.0.0.1 {port} 2"] + GUEST[:1] + ["1|@waitrefused", "10|@netinfo"],
    }, start_after={"B": ("C", "the host gave us player slot")}, extra_mods={"C": [EXTRA_MOD]}, apart=("C",),
        timeout=900))
    refused_with_mod = rf"(?m)mods differ.*: +\+{EXTRA_MOD}\r?$"
    received = result.logs.get("B", "").count("event ReceiveHistory")
    result.check({
        "A": ["peer says lists match=true", "peer says lists match=false", "join refused, partner's mods differ",
              "refused: its slot is free again"],
        "B": ["the host gave us player slot 1", "match=true", "entering Avenger as mirror"],
        "C": ["the host refused the join: mods differ:", "guest: dropped the dead connection to the host"],
    }, forbid={
        "C": ["event ReceiveHistory", "entering Avenger"],
    }, match={"A": [refused_with_mod], "C": [refused_with_mod]},
        also=[] if received == 1 else [f"B: received {received} histories, not 1"])


# a run of three or four copies leases both pairs: "{port}" is pair 0's port, and pair 1's is free for a second host
SECOND_HOST_PORT = BASE_PORT + PORT_STEP
JOINED = re.compile(r"partner joined: player slot \d+ \(wanted \d+\)")


def test_recenthosts(play):
    # One guest process joins two hosts in turn and asks each for the slot it had there. B joins A (player 1), goes back
    # to the main menu and joins C as the player 2 it remembers there, goes back again and opens JOIN CO-OP: it lists
    # C, then A, with the host's name, under the panel's title, with Cancel at the right (@shot). A click on A joins A,
    # and B asks A for player 1. Both campaigns have three players, so A would give B the player 2 it played at C if B
    # asked for it. On each host's Avenger B leaves only once it has told that host "map loaded" (@waitmaploaded): the
    # host's @waitloaded counts it.
    c = SECOND_HOST_PORT
    result = play(Scenario({
        "A": HOST[:3] + ["0.01|@players 3", "1|@waitconn", "1|@waitloaded 1", "1|@waitguests 0", "1|@waitloaded 2",
                         "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
        # the main menu's bar comes up some seconds after the map change: @remember and the Join button need it
        "B": GUEST + ["1|@waitmaploaded", "2|@mainmenu", f"5|@remember 127.0.0.1 {c} 2", f"1|@connect 127.0.0.1 {c}",
                      # the main menu's bar comes up some seconds after the map change
                      "1|@waitstrategy", "1|@waitmaploaded", "2|@mainmenu", "6|@clickui CoopJoinButton", "3|@shot",
                      "1|@clickrow CoopRecentHosts 1", "1|@waitstrategy", "1|@waitfp", "1|@histinfo"],
        "C": ["2|@newcampaign", "1|@waitstrategy", f"1|@hostcoop {c}", "0.01|@players 3", "1|@waitconn 900",
              "1|@waitloaded 1", "1|@histinfo"],
    }, apart=("C",), timeout=1500))
    print(f"screenshots: {result.shots}")
    joins_a = JOINED.findall(result.logs.get("A", ""))
    result.check({
        "B": ["mainmenu: exit to the main menu accepted", "gallery: clickrow CoopRecentHosts 1", "join: recent host 1",
              f"recent hosts: joined 127.0.0.1:{c}", "entering Avenger as mirror",
              f"mission loading: begin (connecting to 127.0.0.1:{c})",
              "shot: drawn CoopJoinTitle on CoopJoinScreen: JOIN CO-OP / Click a host you joined before, or enter an "
              "address.", "shot: drawn CoopJoinCancel on CoopJoinScreen: Cancel"],
        "C": ["partner joined: player slot 2 (wanted 2)"],
    }, match={
        "B": [rf"join screen: recent hosts \d+: \S.* - 127\.0\.0\.1:{c} - last joined \d{{4}}-\d\d-\d\d"
              rf" / \S.* - 127\.0\.0\.1:{BASE_PORT} - last joined \d{{4}}-\d\d-\d\d",
              # the click on A opens the joining screen at once
              rf"join: recent host 1[\s\S]*mission loading: begin \(connecting to 127\.0\.0\.1:{BASE_PORT}\)"],
    }, also=[] if joins_a[-1:] == ["partner joined: player slot 1 (wanted 1)"]
        else [f"A: B's last join was {joins_a[-1:]}, not player slot 1 (wanted 1)"])
