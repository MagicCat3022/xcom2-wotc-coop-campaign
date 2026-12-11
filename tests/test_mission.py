"""Missions with two copies: A hosts a cheat-start campaign, B joins as guest 1.

The host fills a squad of four, gives the last two soldiers to the guest and launches a Guerrilla Op. It closes
the connection while it builds the mission (single player: aliens and objectives) and reopens it at its first
turn; the guest goes back to the main menu, reconnects, gets the mission history and loads the map as a
watcher. At mission start the XCom group splits by owner, so a round runs host group, guest group, aliens.
"""
import re

import pytest

from coopkit import fixtures
from coopkit.runner import Scenario, line_problems
from tests.test_strategy import (FIXTURE_HOST, FIXTURE_START, GUEST, HOST, HOST_TIME, NEXT_PART, PER_PLAYER, SCAN_HOST,
                                 launch_paused, shot_problems, split_parts)

# squad of four, two soldiers per player, and a mission to launch
SQUAD = ["1|@squad 4", "1|@tagsquad", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"]
# the launch loads the mission map directly; its drop-ship briefing waits there for a key once the map is
# generated (@missionstart presses it)
LAUNCH = ["2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@missionstart"]
# the launch a player makes on the Geoscape: the mission's map item, then its Launch button, which opens Squad
# Select once the flights are done; a player clicks there after the squad has lined up. The mission screen gives the
# host the baton (CoopEditGate): the launch's flights run on the holder's clock.
# the host's Squad Select reads as one a guest cannot copy (robojumper's): the guest's squad panel has Loadout buttons, with
# the control lent, and no Open Squad Select button (CoopGuestViewSteps)
REPLACED = "1|@squadkind replaced"
OPEN_MISSION = ["2|@openmission MissionSource_GuerillaOp", "1|@waitbaton", "3|@missionlaunch",
                "1|@waitscreen UISquadSelect 300", "1|@waitlineup"]
# the guest asks for the baton (its research screen); the host says yes
ASK = ["1|@open research", "3|@screens"]
ANSWER = ["1|@waitprompt", "1|@batonanswer yes", "3|@screens"]
# the host's launch frames: made without the baton they stay on the host, and its flights never move
LAUNCH_FRAMES = ["Set Pending Point Of Travel", "Store cross continent mission reference", "Preparing Tactical Battle",
                 "Launch Mission Selected"]
# the golden path's first story objectives in the order they start (X2StrategyElement_DefaultObjectives)
CHAIN = ["T1_M1_AlienBiotech", "T1_M1_AutopsyACaptain", "T1_M2_HackACaptain", "T1_M2_S3_SKULLJACKCaptain",
         "T1_M3_KillCodex", "T1_M3_S0_RecoverCodexBrain"]
N, I, C = "not_started", "in_progress", "complete"
OBJSTATE = re.compile(r"CoopObjective: objstate (\S+)")
# a copy's @vischeck line, a history it received in the mission (its number of frames, and the frame its screen
# showed then: -1 when it did not watch a turn), and its entry to a mission
VISCHECK = re.compile(r"vischeck frame=(-?\d+) oldest=(-?\d+) latest=(-?\d+) objects=(\d+) missing=(\S*)")
HISTORY_READ = re.compile(
    r"(?:partial history received|full history received during the mission)\D*frames=(\d+) shown=(-?\d+)")
ENTERED = "entering the mission as a watcher"
# a guest's launch screen for a mission launch (not a join, a host that left or the way back), and what its screen
# shows in a frame (@coverwatch): the game's own pictures of a launch, as the host sees them
LAUNCH_BEGIN = re.compile(r"CoopLoading: mission loading: begin (?!\()")
COVER = re.compile(r"CoopCover: cover: (.+) on (\S+)")
COVERED = ("movie", "drop-ship briefing", "black map with the load animation")
# the launch's mission map: how long it stayed black under the game's load animation (CoopMissionLoading.End)
BLACK_GAP = re.compile(r"mission loading: the mission map was black under the load animation for (\d+) ms")
# the guest's drop-ship briefing names the host's mission (CoopBriefingStart)
BRIEFING_MISSION = r"drop-ship briefing: start shows operation=\S.* place=\S.* mission=\S+ objectives=[1-9]"
# a launch's mission map stops its loading movie once the game's load animation is up (HoldLoadingMovie), or 2 s on
ANIMATION_UP = "mission loading: the game's load animation is up under the loading movie"
ANIMATION_DOWN = "mission loading: the game's load animation is not up under the loading movie"
# each copy's player name (@playername): lab copies share one Steam name
NAMES = {"A": "Ann", "B": "Bob"}
NAME_STEP = {tag: f"1|@playername {name}" for tag, name in NAMES.items()}
# B's turn: Tab's cycling twice while the mouse is on a host soldier (the cycling offers only units with actions, so
# never the host's soldiers on B's turn), then two clicks on it (CoopTacticalController); the harness's step lines
# bound what each step logged
CYCLED = "cmd=@cyclesoldier owner:0"
CLICKED = "cmd=@clicksoldier owner:0"
CLICK_TOAST = "toast: Ann moves this soldier on their turn"
CHAT = "Squad two moving"
# the guest's chat in the first frames of its mission HUD, and the host's line that comes in them: the guest's window is
# the game's, built before the HUD (the keys and the lines wait for its Flash clip), and the host's is ours. The key
# waits for the HUD (@waitscreen UITacticalHUD): until it is on the stack, the screens of the load own the window's area
# and the key opens nothing (run 20261204-121252-test_mission-b_9_bdh4, with steps 0.3 s apart)
EARLY_CHAT = "Ready when you are"
HOST_CHAT = "Over to you"
# every line that reaches the guest's window shows in it: Ann's, the guest's two and the host's
GUEST_LINES_SHOWN = r"(chat line shown in UIMultiplayerChatManager[\s\S]*){4}"
# the guest's ping in a shot's lines (CoopContentTests.LogDrawn): its label, marker, arrow and whether its tile is on
# screen; the label is Bob's name in his colour, the green of player 2's flag tag
PING_LABEL = "shot: drawn CoopPing on UIWorldMessageMgr: Bob colour=53B45E"
PING_MARKER = "shot: drawn CoopPingMarker on the map: Bob"
PING_ARROW = "shot: drawn CoopPingArrow on UISpecialMissionHUD: Bob"
PING_ON_SCREEN = "shot: ping spot on screen=true: Bob"
PING_OFF_SCREEN = "shot: ping spot on screen=false: Bob"
# the ping's marker and sound on each machine (CoopPingMark.Show), and its arrow taken off once the guest's camera
# shows its tile (CoopPingMark.Tick)
PING_CUES = r"ping CoopPing1_\d+ marker=GoHere_Destination at .* sound=TacticalUI_Waypoint playing=[1-9]"
PING_ARROW_REMOVED = r"ping CoopPing1_\d+ on screen: arrow removed"
# the soldier panel of a shot in the copy's own turn, with the soldier it selected
OWN_SOLDIER = r"shot: drawn SoldierInfo on UITacticalHUD: (?!\(no soldier\))\S"
# the chat window in a shot: the game's own on a guest in a mission, ours on the host and on the Avenger
GUEST_WINDOW_SHOWN = r"shot: shown UIMultiplayerChatManager in the modal movie"
HOST_WINDOW_SHOWN = r"shot: shown CoopChatWindow in the modal movie"
# what a copy's shot shows while it watches the other player's turn: that turn's banner and the objectives, and none
# of the soldier panel, its weapon and its perks (CoopWatchHUD). The mission has no Chat button: the key H opens the row.
WATCH_HUD = [r"shot: drawn Objectives on UITacticalHUD: \d+ lines"]
NO_CHAT_BUTTON = "shot: drawn CoopMissionChat"
NO_SOLDIER = ["shot: drawn SoldierInfo on", "shot: drawn Weapon on", "shot: drawn Perks on"]
PANELS = re.compile(r"CoopPanels: panels: watching=(\w+) soldier=(\w+) weapon=(\w+) perks=(\w+) objectives=(\w+)")


def vischecks(text: str) -> list[dict]:
    """Every "@vischeck" line of a log, in order: the history indexes of the visibility manager's newest and oldest
    frames, the history's last index, the objects the newest frame names and the ones without a state at its index,
    and the frame the copy showed when the last history it received in that mission arrived (-1: none arrived since
    it entered the mission, or it did not watch a turn)."""
    found, shown = [], -1
    for line in text.splitlines():
        if ENTERED in line:
            shown = -1
        elif m := HISTORY_READ.search(line):
            shown = int(m[2])
        elif m := VISCHECK.search(line):
            found.append({"frame": int(m[1]), "oldest": int(m[2]), "latest": int(m[3]), "objects": int(m[4]),
                          "missing": [int(i) for i in m[5].split(",") if i], "shown": shown})
    return found


def vis_problems(key: str, text: str) -> list[str]:
    """At each @vischeck of a copy, the visibility manager holds no frame from before the last history it received
    (a received history replaces the frames it shows; its first frame is the one the copy showed then), and its newest
    frame names no object that lacks a state at the frame's index."""
    checks = vischecks(text)
    if not checks:
        return [f"{key}: no @vischeck line"]
    problems = []
    for n, c in enumerate(checks, 1):
        if c["oldest"] < c["shown"]:
            problems.append(f"{key}: @vischeck {n}: the oldest visibility frame {c['oldest']} predates the history "
                            f"received while frame {c['shown']} showed")
        if c["missing"]:
            problems.append(f"{key}: @vischeck {n}: visibility frame {c['frame']} names objects {c['missing']} that "
                            f"have no state there")
    return problems


def click_problems(text: str) -> list[str]:
    """B's Tab cycling (from the first @cyclesoldier step to the first @clicksoldier step) selects none of the host's
    soldiers and shows no toast; the two clicks on a host soldier show one."""
    cycled, clicked = text.find(CYCLED), text.find(CLICKED)
    if cycled < 0 or clicked < cycled:
        return [f"B: no {CYCLED!r} line before {CLICKED!r}"]
    between = text[cycled:clicked]
    found = [] if "select blocked unit=" not in between else ["B: the cycling tried a host soldier"]
    found += [] if CLICK_TOAST not in between else ["B: the cycling showed the click's toast"]
    count = text.count(CLICK_TOAST)
    return found + ([] if count == 1 else [f"B: {count} click toasts, not 1"])


def cover_problems(key: str, text: str) -> list[str]:
    """After the launch's "mission loading: begin", the game's drop-ship briefing is up in the last frame of the map the
    launch began on (the Avenger, where the briefing's first frames come after the begin), and from that map's change
    to the first frame of the mission map ("cover: mission view") a full-screen movie, the briefing or the mission map's
    black screen under the game's load animation covers each frame (@coverwatch), as on the host's launch: the guest
    sees neither the main menu nor a black screen without the load animation. Prints how long the map was black."""
    begin = LAUNCH_BEGIN.search(text)
    if not begin:
        return [f"{key}: no launch screen began"]
    frames = [(m[1], m[2]) for m in COVER.finditer(text, begin.end())]
    left = next((n for n, (what, _) in enumerate(frames) if what == "movie"), None)
    if left is None:
        return [f"{key}: no map change followed the launch"]
    if left == 0:
        return [f"{key}: no frame between the launch and the next map's loading movie"]
    end = next((n for n, (what, _) in enumerate(frames) if what == "mission view"), None)
    if end is None:
        return [f"{key}: the mission map never showed"]
    gap = BLACK_GAP.search(text, begin.end())
    print(f"{key}: the mission map was black under the load animation for {gap[1] if gap else '(not logged)'} ms")
    found = [] if gap else [f"{key}: no line says how long the mission map was black"]
    found += [] if frames[left - 1][0] == "drop-ship briefing" else \
        [f"{key}: the last frame on {frames[left - 1][1]} showed: {frames[left - 1][0]}"]
    return found + [f"{key}: between the launch and the mission, the screen showed: {what} on {where}"
                    for what, where in frames[left:end] if what not in COVERED]


def panel_problems(key: str, text: str) -> list[str]:
    """In no frame of the copy's @panelwatch while it watches another player's turn does the HUD show the soldier panel,
    its weapon or its perks; the first frame it watches shows the objectives, with no intro fade left to run; after it
    first watches, the soldier panel shows again in its own turn."""
    frames = PANELS.findall(text)
    if not frames:
        return [f"{key}: no @panelwatch line"]
    found = [f"{key}: a frame while watching showed soldier={s} weapon={w} perks={p}"
             for watching, s, w, p, _ in frames if watching == "true" and "true" in (s, w, p)]
    first = next((n for n, frame in enumerate(frames) if frame[0] == "true"), None)
    if first is None:
        return found + [f"{key}: no frame while watching"]
    if frames[first][4] != "true":
        found.append(f"{key}: the first frame while watching hid the objectives")
    if not any(watching == "false" and s == "true" for watching, s, _, _, _ in frames[first:]):
        found.append(f"{key}: the soldier panel never showed again in its own turn")
    return found


def second_window_problems(tag: str, text: str, marker: str) -> list[str]:
    """A guest in a mission has the game's chat window, and a second one beside it crashes the screen: after `marker`
    (its leaving the Avenger, where our window is the one it has) the copy creates no chat window and shows none of
    ours. Its log before the marker may hold both."""
    at = text.find(marker)
    if at < 0:
        return []   # the test's own expectation of the marker reports it
    return [f"{tag}: after {marker!r}: {line!r}"
            for line in ("chat window created in the modal movie", "shot: shown CoopChatWindow in the modal movie")
            if line in text[at:]]


def test_mission(play):
    # one full round: host group, guest group, aliens (AI turn on the host), then the host's group again and the
    # guest's. The host ends its first turn only once the guest's mission map is up (its second "CoopLoaded") and the
    # guest has watched it for a few seconds. Turn order: 0 XCom player, 1 host group, 2 guest group, 3 alien player.
    # The fingerprint barrier sits in the guest's second turn, whose hand-over brings the frames of the aliens' turn
    # and the host's second turn. At the guest's second turn, its visibility manager holds no frame from before the
    # history it received last (@vischeck). The run keeps the game's normal speed (Scenario.normal_speed): its long
    # animations keep the hand-overs' races in reach, which Zip Mode's short ones would close.
    # The players have names (Ann hosts, Bob joins): the host's soldier list tags the guest's soldiers with Bob's name,
    # each banner names the other player, and in its first turn the guest presses Tab twice and clicks a host soldier,
    # pings and chats with the key H (the chat window is hidden over the Armory); the host sees Bob's ping and line. Once the guest's map is up,
    # the host pings with the player's command (CoopPing, Alt + left click) and the guest sees Ann's ping. The guest
    # pings one of its own soldiers, which the camera shows: a second later its label and marker show and no arrow
    # does. Then it pings the alien farthest off its screen: the arrow shows, and the first ping's marker is gone (a
    # player's next ping replaces their last). The guest's camera then moves to that alien, at most 3,000 units a
    # second (DefaultCamera.ini), and once it is there (@lookat waits for it, 2 s in run
    # 20261209-163739-test_mission-m_qru175) the arrow is gone while the label still shows. 7 s or more after that ping
    # nothing of it is left: a ping lasts 6 s. Both machines play the ping's sound.
    # The guest's shot before the pings closes the red screens of the mission's first turn, so its shots after the
    # pings are taken at once. From the launch to the mission map, the guest's screen shows what the host's shows: the
    # game's drop-ship briefing with the host's mission, the game's loading movies, and the mission map's black screen
    # under the game's load animation (@coverwatch). The mission map's load waits for the load animation to be up
    # before it stops its loading movie (in run 20261207-131700-test_mission-hduwi0zl the movie ended before the
    # launch's screen was up and the map showed black for 0.05 s).
    # The host's launch leaves the Avenger after the world's pause, under the launch's loading movie (CoopStrategy;
    # launch_paused).
    # A player who watches the other's turn sees that turn's banner, the Chat button and the objectives, the guest
    # from the first frame it watches (a shot as it begins) as the host does (a shot in Bob's turn), and in no frame
    # the soldier panel, its weapon or its perks, which show again in the player's own turn (@panelwatch, and the
    # guest's shot before its pings).
    # A third turn of the host's, after the fingerprint barrier (was test_turn_out_of_actions): the guest ends its
    # second turn, and in its third the host's two soldiers go on overwatch (@useability), which takes all their
    # actions, so the game ends the host's turn by itself, with no End Turn. The guest's group is next, of the same
    # XCom player: the game releases the host's soldiers as it shows the end of the host group's turn
    # (X2Action_UpdateUI, XGPlayer.OnEndTurnVisualized), and the hand-over waits for the visualizer. The checks of
    # that turn, on the host's log after its "mark next part" line:
    # 1. both overwatch abilities are submitted ("useability failed" and "submitted=false" never show);
    # 2. the turn ends with a hand-over to the guest ("handoff: switch sent, watching player 1");
    # 3. while the host watches the guest's turn, none of its units is the active unit (@activeunits).
    # The turn adds no fingerprint barrier: the barrier above stays the last @histinfo of both copies.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + ["2|@barracks", "3|@shot", "1|@hud"] + LAUNCH
        # the guest watches the host's first turn for a few seconds before the hand-over, the docstring's premise
        + ["0|@panelwatch 900", "1|@waitmyturn", "1|@groups", "1|@waitloaded 2", "0.1|@say Ann is here", "1|CoopPing", "7|@endturn",
           "1|@waitbanner BOB'S TURN", "1|@shot", "1|@presskey H", f"1|@chatsend {HOST_CHAT}", "1|@waitmyturn", "1|@groups", "2|@endturn",
           "1|@sendfp", "1|@histinfo", NEXT_PART, "1|@waitmyturn",
           "1|@useability owner:0 Overwatch owner:0", "2|@useability newest:owner:0 Overwatch newest:owner:0",
           "1|@waitwatching", "1|@activeunits"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@coverwatch 900", "1|@waittactical", "0|@panelwatch 900", "0|@waitscreen UITacticalHUD 60", "0|@presskey H",
           f"1|@chatsend {EARLY_CHAT}", "1|@waitwatching", "0|@shot",
           "1|@waitmyturn", "1|@groups", "1|@cyclesoldier owner:0",
           "1|@cyclesoldier owner:0",
           "1|@clicksoldier owner:0",
           "1|@clicksoldier owner:0", "1|@shot", "1|@pingat owner:1", "1|@shot", "1|@pingat offscreen:alien",
           "1|@shot", "0.5|@lookat offscreen:alien", "0.5|@shot", "0.5|@presskey H",
           f"1|@chatsend {CHAT}", "4|@shot",
           "2|@endturn", "1|@waitmyturn", "1|@vischeck", "1|@waitfp 600", "1|@histinfo", "2|@endturn", "1|@waitturn 3"],
    }, timeout=1200, normal_speed=True))
    third_turn = split_parts(result.logs, 2)[1]
    result.check({
        "A": ["guests at launch: [1] single=true", "host: mission built, server reopened; waiting for guests [1]",
              "guest has the mission history: telling it to load the map", "split moved=2",
              "turn banner: YOUR TURN (player 0)", "handoff: switch sent, watching player 1",
              "turn banner: BOB'S TURN (player 1)", "ping from player 1 (Bob)", f"chat Player 2: {CHAT}",
              f"chat Player 2: {EARLY_CHAT}", "chat window created in the modal movie",
              f"chatsend field=tfInput.text typed={HOST_CHAT} press=true release=false open=false",
              "index 3 flags 0", "player team=eTeam_Alien turns=1", "player team=eTeam_XCom turns=2"],
        "B": ["guest: leaving the Avenger now", "guest: reconnected, given player 1",
              "history received outside a mission: visualization of its frames turned off on this map",
              "loading the host's mission as a watcher:", "entering the mission as a watcher", "watching from frame",
              "index 2 flags 0", "first turn after joining: base load path ran, bLoadingSavedGame=False",
              "ping from player 0 (Ann)",
              "turn banner: YOUR TURN (player 1)", "handoff: switch sent, watching player 0",
              "turn banner: ANN'S TURN (player 0)", "chat Host: Ann is here", f"chat Host: {HOST_CHAT}",
              "chat input opened", f"chatsend field=tfInput.text typed={CHAT} press=true release=false open=false",
              f"chatsend field=tfInput.text typed={EARLY_CHAT} press=true release=false open=false",
              ANIMATION_UP, "mission loading: drop-ship briefing CoopBriefingStart shown on",
              "loading screen: laid out as the backdrop of the drop-ship briefing"],
    }, forbid={"A": ["alien=0 lost=", NO_CHAT_BUTTON],
               "B": ["Accessed None 'PRES'", NO_CHAT_BUTTON, ANIMATION_DOWN]},
       match={"A": [PING_CUES] + launch_paused("MissionSource_GuerillaOp"),
              "B": [PING_CUES, PING_ARROW_REMOVED, GUEST_LINES_SHOWN, BRIEFING_MISSION]},
       also=vis_problems("B", result.logs.get("B", "")) + click_problems(result.logs.get("B", ""))
       + [f"third turn: {p}" for p in line_problems(
           third_turn, {"A": ["handoff: switch sent, watching player 1", "active units: none"]},
           forbid={"A": ["useability failed", "submitted=false"]})]
       + second_window_problems("B", result.logs.get("B", ""), "guest: leaving the Avenger now")
       + cover_problems("B", result.logs.get("B", ""))
       + panel_problems("A", result.logs.get("A", "")) + panel_problems("B", result.logs.get("B", ""))
       + shot_problems("A", result.logs.get("A", ""), [([r"shot: drawn CoopOwnerTag on UIPersonnel_Armory: Bob"], [HOST_WINDOW_SHOWN]),
                                                       ([r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: BOB'S TURN / You watch / -"]
                                                        + WATCH_HUD, NO_SOLDIER)])
       + shot_problems("B", result.logs.get("B", ""), [
           ([r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: ANN'S TURN / You watch / -"] + WATCH_HUD, NO_SOLDIER),
           ([OWN_SOLDIER], []),
           ([re.escape(PING_LABEL), re.escape(PING_MARKER), re.escape(PING_ON_SCREEN)], [PING_ARROW]),
           ([re.escape(PING_ARROW), re.escape(PING_OFF_SCREEN)], [PING_MARKER, PING_ON_SCREEN]),
           ([re.escape(PING_LABEL), re.escape(PING_ON_SCREEN)], [PING_ARROW, PING_OFF_SCREEN]),
           ([GUEST_WINDOW_SHOWN], [PING_LABEL, PING_MARKER, "shot: drawn CoopPingArrow", PING_ON_SCREEN, PING_OFF_SCREEN])]))


STAMP = re.compile(r"^\[(\d+\.\d+)\]", re.M)
# the guest's command that loads the host's mission map (CoopTacticalNet.LoadMissionAsWatcher), and that command for
# the map no game has (@missingmap)
MAP_LOAD = "loading the host's mission as a watcher:"
MAP_SENT = MAP_LOAD + " open Plot_CoopMissingMap"
MAP_FAILED = "mission loading: the mission map did not load:"


def trip_problems(text: str) -> list[str]:
    """The guest's loading screen says its trip to the mission map failed within four seconds of the map command
    (CoopMissionLoading.TRIP_SECONDS and a frame), and the guest loads no map again: one map command and one failure
    line (CoopMissionLoading.CheckLoadOverdue loads the mission map only when no load command came)."""
    sent, failed = text.find(MAP_SENT), text.find(MAP_FAILED)
    if sent < 0 or failed < sent:
        return [f"B: no {MAP_FAILED!r} after {MAP_SENT!r}"]
    failed_at = [float(m[1]) for m in STAMP.finditer(text, 0, failed + 1)][-1]
    sent_at = [float(m[1]) for m in STAMP.finditer(text, 0, sent + 1)][-1]
    late = failed_at - sent_at
    found = [] if late <= 4 else [f"B: the failure showed {late:.2f} s after the map command"]
    return found + [f"B: {line!r} {count} times, not once" for line in (MAP_LOAD, MAP_FAILED)
                    if (count := text.count(line)) != 1]


def line_times(text: str, needle: str) -> list[float]:
    """The log's own clock (seconds since its game started) at each line holding needle."""
    return [float(m[1]) for at in (m.start() for m in re.finditer(re.escape(needle), text))
            for m in [list(STAMP.finditer(text, 0, at + 1))[-1]]]


def span_problems(key: str, text: str, start: str, end: str, limit: float) -> list[str]:
    """Each line holding start was followed by a line holding end within limit seconds, on the log's own clock; a start
    with no end after it is a problem too."""
    ends = line_times(text, end)
    found = []
    for at in line_times(text, start) or [None]:
        if at is None:
            return [f"{key}: no {start!r} to time"]
        later = [t for t in ends if t >= at]
        if not later:
            found.append(f"{key}: no {end!r} after {start!r} at {at:.2f} s")
        elif later[0] - at > limit:
            found.append(f"{key}: {end!r} {later[0] - at:.2f} s after {start!r} at {at:.2f} s; expected {limit:g} s at most")
    return found


def test_mission_map_missing(play):
    # The guest's trip from the main menu to the mission map fails: its game has no such map (@missingmap names one no
    # game has). The drop-ship briefing gives way to the loading screen's box, which says so at once, with its Stop
    # waiting button, instead of keeping the guest waiting for STOP_SECONDS, and still says so 25 s later: the guest
    # does not load the map again 20 s after it acknowledged the mission (CheckLoadOverdue). The button takes the
    # screen down and stops the guest's connection.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@histinfo"],
        "B": ["1|@missingmap"] + GUEST
        # the box still says so 25 s after the failed trip: the guest makes no load of its own at 20 s
        + ["1|@waitloading did not load", "1|@shot", "24|@shot", "1|@clickui CoopLoadingStop", "2|@shot"],
    }, apart=("B",), timeout=900))
    failed = ([r"shot: drawn CoopLoadingNoAnswer on CoopLoadingScreen: The mission did not load\.",
               r"shot: drawn CoopLoadingStop on CoopLoadingScreen: Stop waiting"], ["shot: shown CoopBriefingStart"])
    result.check({
        "B": [MAP_SENT, "mission loading: drop-ship briefing CoopBriefingStart removed: the trip has no briefing now",
              "loading screen: Stop waiting pressed",
              "guest: stopped (the player stopped waiting for the host): no more connection attempts"],
    }, forbid={"B": ["Accessed None 'PRES'", "mission loading: no load command"]},
       also=trip_problems(result.logs.get("B", ""))
       + shot_problems("B", result.logs.get("B", ""), [failed, failed, ([], ["shot: shown CoopLoadingScreen"])]))


# the guest's lines when its trip to the mission map arrived (CoopTacticalRuleset) and when its load ended there
ARRIVED = "entering the mission as a watcher"
LOAD_ENDED = "mission loading: end (the mission map shows)"
# the guest's loading screen when the host took it back for the mission (CoopLink.GuestJoined) and when it lost the host
# (CoopMissionLoading.BeginHostLeft: how and what comes next; CLOSED: the host left the campaign), the guest's own load of the mission
# when no load command came (CoopMissionLoading.CheckLoadOverdue), and the guest's line when the host ended the mission
REJOINED = "(the host took us back)"
HOST_LEFT = "mission loading: begin (the host left)"
CLOSED = " left the campaign; You rejoin when"
OVERDUE = "mission loading: no load command"
RETURNS = "the host is going back to the Avenger"


def host_left_problems(text: str, at_join: bool) -> list[str]:
    """The guest's screen says that the host left after the host took the guest back for the mission: in the join's
    step 2, before the host's load command (the trip to the mission map has not arrived), or during the load of the
    mission map (the trip arrived and that load had not ended). at_join: the host left in step 2. After it the guest
    stays off the mission: no trip to the mission map, and no load of its own (OVERDUE, forbidden by the caller)."""
    left = text.find(HOST_LEFT)
    rejoined = text.rfind(REJOINED, 0, left) if left >= 0 else -1
    if rejoined < 0:
        return [f"B: no {HOST_LEFT!r} after {REJOINED!r}"]
    arrived = text.find(ARRIVED, rejoined, left)
    found = [f"B: {line!r} after {HOST_LEFT!r}: the guest went on to the mission"
             for line in (ARRIVED, LOAD_ENDED) if line in text[left:]]
    if at_join and arrived >= 0:
        found.append(f"B: {ARRIVED!r} before {HOST_LEFT!r}: the host's load command came before it quit")
    if arrived >= 0 and LOAD_ENDED in text[arrived:left]:
        found.append(f"B: {LOAD_ENDED!r} before {HOST_LEFT!r}: the host did not leave during the guest's load")
    return found


@pytest.mark.parametrize("how", ["quit", "join", "return"])
def test_mission_load_cut(play, how):
    # The host leaves after the guest rejoined it for the mission. quit: 2-3 s after the guest rejoined, the host's
    # game closes (@quit), in the join's step 2 or during the guest's load of the mission map, as the race between the
    # mission's history and the quit goes (the host's load command went out 0.9 s after step 2 in the runs of
    # 2026-12-08, so the quit came during the load). join: the host's game closes as the guest rejoins it, in the
    # join's step 2, before the host's load command. The guest holds its answer to the first mark of the mission's
    # history 15 s (@holdmark), so that command waits as long: the host sends it 0.87-0.93 s after the join's step 2,
    # and a @waitjoins with no hold passed 0.96 s after the join, after the load command (run
    # 20261208-212442-test_mission_load_cut[join]-4__835sf).
    # The guest does not wait for that mark: the host may quit before it sends one (run
    # 20261209-104620-test_mission_load_cut[join]-iy3vn11y: @waitjoins passed 0.3 s after the join).
    # Either way the guest's screen says that the host left and why, and the guest goes to the main menu to wait for
    # the host and stays off the mission: its own load of the mission 20 s after the mission's history
    # (CoopMissionLoading.CheckLoadOverdue) does not come. return: the guest's trip to the mission map arrives, the host
    # ends the mission (EndBattle) before the guest's load ends, and the guest goes back to the Avenger through the
    # main menu. On the main menu the guest's loading screen does not say that the mission map did not load
    # (CoopMissionLoading.CheckTrip): the trip ended on the mission map. The host's turn reaches the mission's end only
    # once its visualizer has played the mission's start, 3 to 12 s after the first turn began, longer than the
    # guest's rejoin and load in run 20261208-212609-test_mission_load_cut[return]-sczm__35. The guest's held answer
    # puts its load after that, and the host ends the mission once it has told the guest to load the map
    # (@waitmissionack). The guest's game freezes 8 s as its load of the mission map starts, so the host's report and
    # close come in the map's first frames, before its UI is up (the report came 0.01 s after EndBattle and 0.4 s after
    # the load command in run 20261210-075826-test_mission_load_cut[return]-sm4et_dn). The guest's mission summary
    # waits for the map's UI, shows once it is up, and the guest's leave waits for its close.
    # Breaks: CoopLink.GuestLostHost reads a close in step 2 as the mission build's: the guest showed no "host left"
    # screen and loaded the mission alone 20 s later (run 20261207-025415-test_mission_load_cut[quit]-fghkbx_u).
    # CoopMissionSummaryView.Open pushes the summary in the map's first frames: UIMovie.LoadScreen drops it, it never
    # shows, and the guest's leave waits for its close for good (run sm4et_dn: @waitstrategy timed out).
    quits = how != "return"
    hold = {"quit": [], "join": ["1|@holdmark 15 nowait"], "return": ["1|@holdmark 15"]}[how]
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + (["1|@waitjoins 2", "1|@histinfo", "1|@quit"] if how == "quit"
           else ["1|@waitjoins 2", "0|@histinfo", "0|@quit"] if how == "join"
           else ["1|@waitmissionack 1", "1|EndBattle true", "1|@waitpostmission", "1|@waitguests 1", "1|@sendfp",
                 "1|@histinfo"]),
        # the guest stays off the mission past its 20 s load deadline (CheckLoadOverdue): @netinfo comes after it
        "B": GUEST + hold + (["1|@waitloading back in the campaign", "25|@netinfo"] if quits
                             else ["1|@waitloading returning to the avenger", "1|@waitstrategy", "1|@waitfp 600",
                                   "1|@histinfo"]),
    }, apart=("B",) if quits else (), timeout=900 if quits else 1200,
        freezes=[] if quits else [("B", "B", "loading the host's mission as a watcher:", 8)]))
    b = result.logs.get("B", "")
    if quits:
        also = host_left_problems(b, how == "join")
    else:
        arrived = b.find(ARRIVED)
        cut = b.find(RETURNS, arrived) if arrived >= 0 else -1
        also = [] if cut >= 0 and LOAD_ENDED not in b[arrived:cut] else [
            f"B: no {RETURNS!r} between {ARRIVED!r} and {LOAD_ENDED!r}: the host did not leave during the guest's load"]
    result.check({
        "B": [HOST_LEFT, CLOSED] if quits else ["mission loading: begin (back to the Avenger)",
                                                "summary: waits for the mission map's UI", "summary: shows",
                                                "summary: closed by the player"],
    }, forbid={"B": [MAP_FAILED, OVERDUE]}, also=also)


def test_geolaunch(play):
    # The host launches missions from its Geoscape while the guest holds the baton and runs the campaign's clock
    # (the host's Geoscape watches it, paused). Opening a mission screen gives the host the baton, which it keeps
    # until the mission starts or the launch is cancelled; a guest request in between waits behind the wait dialog
    # over the guest's screen, and the cancel or the mission ends the wait. One campaign, in order:
    # 1. a Council mission in a region next to the Avenger's: its launch flies the Avenger there, then Squad Select
    #    opens; the host backs out. The mission screen's wait dialog is up until the baton arrives; the bot clicks
    #    Launch 4 s later.
    # 2. a Guerrilla Op in the starting region: the guest asks while the host's mission screen is open and the host
    #    closes it: the guest gets the baton. The host opens it again (taken back once the guest closes its
    #    research) and launches (the Avenger flies back), and the guest asks during Squad Select: backing out gives
    #    it the baton.
    # 3. the Guerrilla Op again, the guest's clock running: the guest asks during Squad Select, the host launches,
    #    the Skyranger flies, the mission starts with the guest in it, one turn each. The mission ends; back on the
    #    Avenger the guest asks again and gets the baton.
    # The host's @sendfp / the guest's @waitfp: the guest asks once the host's screen is up.
    result = play(Scenario({
        "A": HOST + ["1|@squad 4", "1|@tagsquad", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
                     # the guest opens its Geoscape and runs its clock before the host's first launch; no host step sees
                     # the guest's Geoscape
                     "1|@spawnfar MissionSource_Council Reward_Supplies", "1|@geoscape", "1|@grant", "15|@screens",
                     "2|@openmission MissionSource_Council", "4|@missionlaunch", "1|@waitscreen UISquadSelect 300",
                     "1|@waitlineup", "2|@closescreen UISquadSelect",
                     # the host's Geoscape takes map clicks again some seconds after Squad Select closes
                     "10|@openmission MissionSource_GuerillaOp", "1|@sendfp"] + ANSWER
             + ["1|@closescreen UIMission", "1|@waitnobaton"] + OPEN_MISSION + ["1|@sendfp"] + ANSWER
             # the guest uses the baton and closes its research before the host's mission screen takes the baton back;
             # no host step sees the guest's research close
             + ["1|@closescreen UISquadSelect", "1|@waitnobaton", "12|@screens"] + OPEN_MISSION + ["1|@sendfp"] + ANSWER
             + ["2|@tagsquad", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0",
                "1|@waittactical", "1|@missionstart", "1|@waitmyturn", "1|@waitloaded 2", "2|@endturn",
                "1|@waitmyturn", "1|@markloaded", "2|EndBattle true", "1|@waitpostmission", "1|@waitloadedsince 1",
                "2|@dismiss", "1|@syncfp"] + ANSWER + ["1|@waitnobaton", "1|@waitfp 300", "1|@histinfo"],
        "B": GUEST + ["1|@waitbaton", "1|@geoscape", "1|@waitnobaton", "1|@waitfp 600"] + ASK
             + ["1|@waitbaton", "3|@screens", "2|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@waitfp 600"]
             + ASK + ["1|@waitbaton", "3|@screens", "2|@closescreen UIChooseResearch", "1|@geoscape", "1|@waitnobaton",
                      "1|@waitfp 600"] + ASK
             + ["1|@waittactical", "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@passturns", "1|@waitstrategy",
                "1|@waitsynced", "2|@batonreq", "1|@waitbaton", "2|@sendfp", "1|@histinfo"],
    }, timeout=2400))
    result.check({
        "A": ["openmission top=UIMission_Council", "edit screen UIMission_Council opened without baton",
              "baton grant received", "waitscreen found=UISquadSelect", "waitlineup found=UISquadSelect",
              "openmission top=UIMission_GOps", "mission screen closed, no launch under way, handing over the requested baton",
              "last edit screen closed, handing over the requested baton",
              "edit screen UIMission_GOps opened without baton", "squadlaunch canLaunch=true",
              "waitscreen found=UISkyrangerArrives", "guests at launch: [1] single=true",
              "host: mission built, server reopened; waiting for guests [1]", "split moved=2",
              "'S TURN (player 1)", "host: back on the Avenger: server reopened; waiting for guests [1]"],
        "B": ["baton request queued by partner", "last edit screen closed, handing over the requested baton",
              "loading the host's mission as a watcher:", "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost="] + [f"local frame without baton: CC {frame}" for frame in LAUNCH_FRAMES],
               "B": ["Accessed None 'PRES'", "baton request: already sent"]},
       match={"A": [r"openmission id=\d+ source=MissionSource_Council region=(\S+) avengerRegion=(?!\1 )\S+ ",
                    # the Avenger flies on the host's running clock
                    r"waitscreen top=\S+ baton=true timescale=[1-9]\d* destination=\d+ avenger=flying"]})
    a, b = result.logs["A"], result.logs["B"]
    assert a.count("baton prompt answered: hand it over") == 4, "the host did not answer four guest requests"
    assert a.count("edit screen UIMission_GOps opened without baton") == 2, "a Guerrilla Op screen did not ask"
    assert b.count("baton request queued by partner") == 3, "a guest request did not wait for the host's launch"
    # what the guest sees while its request waits: the wait dialog over its research screen (stack logged top first)
    assert len(re.findall(r"CoopHarness: screens .*UIProgressDialogue.*UIChooseResearch", b)) == 3, \
        "the guest's wait dialog was not over its research screen each time"


# the host's lend for a guest's soldier in the squad (CoopSquadLend), and its @squadshown line of a soldier: the
# utility items that soldier's slot on Squad Select shows (an image each, "-" for an empty slot) and the ones the
# soldier holds in the history
LENT = re.compile(r"squad select: control lent to player 1 for .+ \(soldier (\d+)\)")
SQUAD_SHOWN = re.compile(r"squad select shows unit (\d+): utility=\[([^\]]*)\] holds=\[([^\]]*)\]")


def lend_problems(log: str) -> list[str]:
    """The host lent control for one soldier of the guest. Of its two @squadshown lines of that soldier, before the lend
    and after control came back: the soldier holds other utility items after, and its slot shows each item it holds."""
    lent = LENT.search(log)
    if not lent:
        return ["A: no lend"]
    shown = [(utility, holds) for unit, utility, holds in SQUAD_SHOWN.findall(log) if unit == lent[1]]
    if len(shown) != 2:
        return [f"A: {len(shown)} Squad Select lines of soldier {lent[1]}, not 2"]
    (_, before), (utility, after) = shown
    found = [] if after != before else [f"A: soldier {lent[1]} holds the same utility items after the lend: [{after}]"]
    if not after or any(item not in utility.split(",") for item in after.split(",")):
        found.append(f"A: Squad Select shows soldier {lent[1]} with [{utility}], the soldier holds [{after}]")
    return found


def wait_dialog_problems(log: str) -> list[str]:
    """The guest's wait dialog (a UIProgressDialogue) shows with its Movie set."""
    return [f"B: {m[0]!r}" for m in re.finditer(r"Accessed None 'Movie'\s+UIProgressDialogue\b.*", log)]


def test_squad_lend(play):
    # A guest changes its own soldier's loadout while the host picks the squad (CoopSquadLend). Squad slots 1-2 hold
    # the host's soldiers, 3-4 the guest's (@tagsquad). The guest's squad panel has a loadout button for each of its
    # soldiers; the first of them opens that soldier's loadout (@clickrow CoopSquadList button: the squad panel's rows
    # follow the order of the host's screen). One Squad Select, in five parts; each copy logs a "mark next part" line
    # between them, and a part's checks read only its own lines. The guest closes the base game's debug red screens
    # first: a dialog pushed over a red screen shows before its Movie is set (UIScreenStack.ForceStackOrder), which
    # logs "Accessed None 'Movie'" for the guest's wait dialog.
    # 1. Owner strips (was test_squadselect): each of the four soldiers' slots shows its owner under the card, "< ANN >"
    #    (hosting split them 1-2 host, 3-4 player 2). A click on the right arrow of the third slot from the left gives
    #    it to the next player, the host (@shot before and after). The copies agree (@sendfp / @waitfp, @histinfo).
    # 2. Other owners' soldiers (was test_squad_others, first part): the guest opens the loadout of the host's soldier
    #    in squad slot 1: the screen closes, and the guest asks for no control, so the host lends nothing.
    # 3. Cycling (was test_squad_others, second part): the guest opens its own soldier's loadout from its squad panel
    #    and gets control lent. Its soldier cycling goes to the host's soldier (UIArmory.CycleToSoldier, as the next and
    #    previous soldier buttons call it): the screen closes by itself, and control goes back to the host. The host
    #    lends once in parts 2 and 3 together. The copies agree.
    # 4. The lend: the request gets control lent at once, with no prompt, and the host's Squad Select waits under a
    #    dialog that names the change. The host asks for control back once the guest has it; the guest's loadout holds
    #    it until the guest closes the screen. The guest equips another item in the soldier's first utility slot and
    #    closes the loadout: control comes back with the change, and the host's Squad Select shows the soldier with
    #    the items it holds (@squadshown before the lend and after). The copies agree. The host's @signal tells the
    #    guest that its "before" line is logged.
    # 5. Take control back (was test_squad_takeback): the host presses Take control back while the guest changes the
    #    soldier's loadout. The guest equips another item in the first utility slot and waits with the loadout open;
    #    the host, once it has that change, presses the dialog's button. The guest's loadout closes, control comes back
    #    with the change, and the host's Squad Select shows the soldier with the items it holds (@squadshown before the
    #    lend and after). The copies agree, and the host launches the mission with the guest in it.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + [REPLACED, "1|@geoscape", "1|@screens"] + OPEN_MISSION
        + ["2|@shot", "1|@squadowner 1 next", "2|@shot", "1|@squadowner 1 give", "1|@dialogok", "2|@shot",
           "1|@sendfp", "1|@histinfo", NEXT_PART,
           "1|@waitnobaton", "1|@waitbaton", "2|@screens", "1|@sendfp", "1|@histinfo", NEXT_PART,
           "1|@squadshown", "1|@signal", "1|@waitnobaton", "1|@screens", "1|@waitbaton",
           "2|@squadshown", "1|@sendfp", "1|@histinfo", NEXT_PART,
           "1|@squadshown", "1|@signal", "1|@waitnobaton", "1|@waitfp 300", "1|@cancelwait", "1|@waitbaton",
           "2|@squadshown", "1|@sendfp", "1|@histinfo", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240",
           "2|@clickui Button0", "1|@waittactical", "1|@missionstart", "1|@waitmyturn", "1|@waitloaded 2"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waitfp 600", "1|@closescreen UIRedScreen", "1|@closescreen UIRedScreen", "1|@histinfo",
           "1|@guestsquad", "2|@loadout 0", "2|@screens", NEXT_PART,
           "1|@clickrow CoopSquadList button", "1|@waitbaton", "2|@fselect 0", "2|@screens",
           "1|@closescreen UIArmory_Loadout", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo", NEXT_PART,
           "1|@waitsignal 120", "3|@clickrow CoopSquadList button", "1|@waitbaton", "1|@ftab utility", "1|@fequip",
           "2|@closescreen UIArmory_Loadout", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo", NEXT_PART,
           "1|@waitsignal 120", "3|@clickrow CoopSquadList button", "1|@waitbaton", "1|@ftab utility", "1|@fequip",
           "1|@sendfp", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo", "1|@waittactical", "1|@waitwatching"],
    }, timeout=1200))
    print(f"screenshots: {result.shots}")
    first, cycle, lend, take_back = split_parts(result.logs, 4)
    # the guest has its name here (Bob): the second player's strips read any name but Ann's
    strip = r"shot: drawn CoopSlotOwner\d on UISquadSelect: < "
    strips = [strip + "ANN >", strip + r"(?!ANN >)[^<>]+ >"]
    lent_line = "squad select: control lent to player 1"
    guest_loadout = ["squad view: loadout of soldier", "fdrive: fequip top=UIArmory_Loadout"]
    result.check(
        # the host's Squad Select reads as replaced (@squadkind): the guest's own Squad Select is refused, with the reason,
        # and its squad panel has Loadout buttons and no Open Squad Select button
        expect={"B": ["guestsquad opened=False",
                      "guest squad select: not opened: the host's Squad Select is replaced by a mod's"]},
        forbid={"A": ["baton prompt: player 1 asks"],
                "B": ["Accessed None 'PRES'", "guest squad select: opened for mission", "open button=True"]},
        match={"A": [r"squad slot 1 -> player 1 .*squadOwners=0111"],
               "B": [r"squad view shown: .* loadout buttons=[1-9]\d* open button=False replaced=True"]},
        # the arrow only previews: the strip reads GIVE (the strips still read the owner); the answer hands it over
        also=shot_problems("A", result.logs.get("A", ""), [
            (strips, [" GIVE >"]),
            (strips + [r"shot: drawn CoopSlotOwner\d on UISquadSelect: < +[A-Z]+ GIVE +>"], []),
            (strips, [" GIVE >"])])
        + [f"refusal part: {p}" for p in line_problems(
            first, {"B": ["guest closed UIArmory_Loadout: soldier"]}, forbid={"B": ["baton requested"]})]
        + [f"cycle part: {p}" for p in line_problems(cycle, {
            "A": ["squad select: control back from player 1"],
            "B": ["baton requested (for soldier", "fdrive: fselect 0 top=", "guest closed UIArmory_Loadout: soldier",
                  "closescreen UIArmory_Loadout not open"]})]
        + ([] if cycle["A"].count(lent_line) == 1
           else [f"A: {cycle['A'].count(lent_line)} lends in the refusal and cycle parts, not 1 (the cycle's)"])
        + [f"lend part: {p}" for p in line_problems(lend, {
            "A": [lent_line, "squad select: dialog up: Bob is changing",
                  "squad select: player 1 has control; asking for it back", "squad select: control back from player 1"],
            "B": guest_loadout})]
        + [f"lend part: {p}" for p in lend_problems(lend["A"])]
        # the host's lend dialog over its Squad Select (the stack logged top first)
        + ([] if re.search(r"CoopHarness: screens .*UIProgressDialogue.*UISquadSelect", lend["A"])
           else ["lend part: A: no lend dialog over Squad Select"])
        + [f"take-back part: {p}" for p in line_problems(take_back, {
            "A": [lent_line, "squad select: dialog up: Bob is changing",
                  "squad select: the host takes control back from player 1", "squad select: control back from player 1",
                  "squadlaunch canLaunch=true", "guests at launch: [1] single=true"],
            "B": guest_loadout + ["squad select: the host takes control back",
                                  "loading the host's mission as a watcher:", "entering the mission as a watcher"]})]
        + [f"take-back part: {p}" for p in lend_problems(take_back["A"])]
        + wait_dialog_problems(result.logs.get("B", "")))


# the guest's soldier and the weapon its edit sends, and each copy's "squad weapons" lines (CoopGuestSquadSteps)
EDIT_SENT = re.compile(r"squad edit sent: player 1 seq 1 soldier (\d+) slot eInvSlot_PrimaryWeapon .* template=(\S+)")
SQUAD_WEAPONS = re.compile(r"squad weapons: (\d+)/(\d+) primary=(\S*) armor=(\S*) utility=(\S*)")
# the guest's second edit (a drop of the soldier's primary weapon) and third (a utility item in its first utility slot)
DROP_SENT = re.compile(r"squad edit sent: player 1 seq 2 soldier (\d+) slot eInvSlot_PrimaryWeapon item (\d+) .* kind=drop")
UTILITY_SENT = re.compile(r"squad edit sent: player 1 seq 3 soldier (\d+) slot eInvSlot_Utility .* kind=equip .* template=(\S+)")
# the Chosen weapons the host adds to the HQ inventory: one primary weapon a rifle, shotgun or sniper rifle soldier can
# take (the AddItem cheat; the conventional and magnetic weapons are infinite items the cheat cannot add)
CHOSEN_WEAPONS = ["ChosenRifle_XCOM", "ChosenShotgun_XCOM", "ChosenSniperRifle_XCOM"]
# the host's change while the guest's first edit waits in its queue: an armor in the HQ inventory, which no edit of the
# guest's takes
UNRELATED_ITEM = "MediumPlatedArmor"
# the item of the race at the end: a vest no soldier holds (the guest's utility edit takes the first item of the list,
# a PlatedVest), so the item's holders show who won
RACE_ITEM = "NanofiberVest"
# the guest's own edits (CoopOptimism): the change drawn on its screen, and the order settled by the host's batch, in ms
# from the click; the undo of an edit that lost a race
DRAWN = re.compile(r"optimistic: \w+ seq (\d+) drawn (\d+) ms after the click \((\d+) frames\)")
SETTLED = re.compile(r"optimistic: \w+ seq (\d+) settled (\d+) ms after the click")
UNDO_SOUND = "undone on screen, negative sound"
TAKEN_BY_HOST = f"toast: Loadout change refused: {NAMES['A']} took that item first."


def edit_problems(logs: dict[str, str]) -> list[str]:
    """The guest sent three edits: a primary weapon, the drop of that weapon, and a utility item. On each copy the
    "squad weapons" lines of the soldier show them in order: before the first edit, after the weapon (the host's frame,
    on the guest the host's batch with it), after the drop (another primary weapon, never none or the dropped one) and
    after the utility item (it is among the soldier's utility items)."""
    sent = EDIT_SENT.search(logs.get("B", ""))
    dropped = DROP_SENT.search(logs.get("B", ""))
    utility = UTILITY_SENT.search(logs.get("B", ""))
    if not (sent and dropped and utility):
        return [f"B: edits sent: weapon {bool(sent)}, drop {bool(dropped)}, utility {bool(utility)}"]
    soldier, template = sent.groups()
    print(f"the guest's edits: soldier {soldier} takes {template}, drops it, takes {utility[2]} as a utility item")
    found = []
    if not soldier == dropped[1] == utility[1]:
        found.append(f"B: the edits name soldiers {soldier}, {dropped[1]}, {utility[1]}")
    for tag in ("A", "B"):
        lines = [m for m in SQUAD_WEAPONS.finditer(logs.get(tag, "")) if m[1] == soldier]
        if len(lines) < 4:
            found.append(f"{tag}: {len(lines)} squad weapons lines of soldier {soldier}, not 4")
            continue
        before, equipped, after_drop, after_utility = lines[:4]
        if before[3] == template or equipped[3] != template:
            found.append(f"{tag}: soldier {soldier} held {before[3]} before and {equipped[3]} after the weapon edit")
        if after_drop[3] in ("", template):
            found.append(f"{tag}: soldier {soldier} holds {after_drop[3]!r} after the drop of {template}")
        if utility[2] not in after_utility[5].split(","):
            found.append(f"{tag}: soldier {soldier}'s utility items {after_utility[5]} lack {utility[2]}")
    return found


def median(values: list[int]) -> int:
    ordered = sorted(values)
    return ordered[len(ordered) // 2] if ordered else -1


def optimism_problems(logs: dict[str, str]) -> list[str]:
    """The guest's four edits each showed on its screen within two frames of the click. The first was applied again on
    top of the host's unrelated batch and settled with no undo; the first three settled. The race (both players took the
    one RACE_ITEM, the host first) undid the guest's fourth edit once, with one negative sound and one notice that names
    the host, and the host refused it once. Each copy's last "squad weapons" lines show the item on one soldier, the
    host's."""
    a, b = logs.get("A", ""), logs.get("B", "")
    drawn = {int(m[1]): (int(m[2]), int(m[3])) for m in DRAWN.finditer(b)}
    settled = {int(m[1]): int(m[2]) for m in SETTLED.finditer(b)}
    print(f"click to preview: {drawn}; median {median([ms for ms, _ in drawn.values()])} ms")
    print(f"click to settled: {settled}; median {median(list(settled.values()))} ms")
    found = []
    if sorted(drawn) != [1, 2, 3, 4] or any(frames > 2 for _, frames in drawn.values()):
        found.append(f"B: edits drawn (seq: ms, frames) {drawn}, not seq 1-4 each within 2 frames")
    if sorted(settled) != [1, 2, 3]:
        found.append(f"B: edits settled {sorted(settled)}, not seq 1-3")
    first = b[b.find("squad edit sent: player 1 seq 1 "):b.find("optimistic: equip seq 1 settled")]
    if "optimistic: re-applied" not in first or "seq 1 no longer applies" in first:
        found.append("B: seq 1 was not applied again on the host's batch before it settled, or it no longer applied")
    counts = {"B refusals": (b.count("squad edit refused by the host: seq 4 why=2 who=0"), b.count("squad edit refused by the host:")),
              "B sounds": (b.count(f"equip seq 4 {UNDO_SOUND}"), b.count(UNDO_SOUND)),
              "B notices": (b.count(TAKEN_BY_HOST), b.count("toast: Loadout change refused")),
              "A refusals": (len(re.findall(r"squad edit refused: player 1 seq 4 .* why=2 who=0", a)), a.count("squad edit refused:"))}
    found += [f"{what}: {right} of seq 4 and {every} in all, not one" for what, (right, every) in counts.items() if (right, every) != (1, 1)]
    for tag in ("A", "B"):
        last = {m[1]: m for m in SQUAD_WEAPONS.finditer(logs.get(tag, ""))}
        holders = [f"{unit}/{m[2]}" for unit, m in last.items() if RACE_ITEM in m[5].split(",")]
        if len(holders) != 1 or not holders[0].endswith("/0"):
            found.append(f"{tag}: the {RACE_ITEM} is on {holders} (soldier/player), not on one soldier of the host's")
    return found


def test_guest_squadselect(play):
    # Spike Q88: the guest has its own Squad Select while the host picks the squad (CoopGuestSquadSelect). The host
    # adds a Chosen rifle, shotgun and sniper rifle to the HQ inventory and opens Squad Select; squad slots 3-4 hold the
    # guest's soldiers (@tagsquad). Once the host's Squad Select has lined up (its @sendfp), the guest opens its own
    # view of the squad (no Launch button, the host's soldiers read-only), opens the primary weapon of its first soldier
    # whose class carries one of the Chosen weapons (@gsweapon), and equips another weapon there (@fequip). The change
    # shows on the guest's screen at once (CoopOptimism, design v2 stage 1); the edit goes to the host (CoopSquadEdit),
    # which applies it as its own frame with no dialog and no control lent, and draws its Squad Select again. The host
    # holds its queue (@holdsquadedits) until the edit is in it and makes an unrelated change first (an armor into the
    # HQ): the guest takes its own frame out before that batch lands and applies the edit again on top, with no undo.
    # Then the host applies the edit (@applysquadedits), and its batch settles it. Both copies' "squad weapons" lines
    # show the weapon, and the copies agree (@sendfp / @waitfp, @histinfo). The same loadout then sends two more
    # edits, each applied by the host and shown by both copies: the Drop Item button of the primary weapon (@gsdrop:
    # the weapon goes back to the HQ, and the slot gets the best infinite weapon) and an item in the first utility slot
    # (@ftab utility, @fequip). Last a race: the HQ holds one NanofiberVest (@singleitem), the guest picks it for its
    # soldier while the host holds its queue, and the host then equips it on its own soldier. The guest's change is
    # undone on its screen with one negative sound, and the host's refusal brings one notice that names the host.
    # The host waits for the second and third edits by their count (@waitsquadapplied), which also sees an edit that
    # came before the step.
    # The guest logs each edit's time from the click to its screen and to its settling batch. Shots: the guest's
    # view, its loadout before and after the edit (and while the edit waits), its view after the loadout closes, the
    # race's end, and the host's Squad Select after the edits (normal graphics: the loadout is a 3D screen).
    # Last a launch with a preview open. Once the guest's last fingerprint matched (its @signal), the host previews Bob
    # for the soldier of squad slot 1 (@squadowner 1 next) and clicks Launch (@squadlaunch). Launch asks the strip's
    # question first (CoopSlotOwner.PressLaunch), the host answers Give (@dialogok), and the mission launches: the split
    # moves three soldiers, and both copies' groups (@groups) hold the given soldier in the group Bob plays.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [f"1|AddItem {item} 1" for item in CHOSEN_WEAPONS] + SQUAD
        + ["1|@geoscape", "1|@screens"] + OPEN_MISSION
        + ["1|@squadweapons", "1|@holdsquadedits 1", "1|@sendfp", "1|@histinfo", "1|@waitsquadqueue 1",
           f"1|AddItem {UNRELATED_ITEM} 1", "3|@applysquadedits 120", "2|@squadweapons", "2|@shot",
           "1|@waitsquadapplied 2 120", "2|@squadweapons", "1|@waitsquadapplied 3 120", "2|@squadweapons", "2|@shot",
           "1|@holdsquadedits 1", f"1|AddItem {RACE_ITEM} 1", f"1|@singleitem {RACE_ITEM}", "2|@sendfp",
           "1|@waitsquadqueue 1", "1|@gsloadout", "1|@waitscreen UIArmory_Loadout 30", "1|@ftab utility",
           f"1|@gsequip {RACE_ITEM}", "3|@applysquadedits 120", "1|@closescreen UIArmory_Loadout", "2|@squadweapons",
           "1|@screens", "1|@sendfp", "1|@histinfo", "1|@waitsignal 330", "1|@squadowner 1 next", "2|@squadlaunch",
           "1|@waitdialog to Bob?", "1|@dialogok", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0",
           "1|@waittactical", "1|@missionstart", "1|@waitmyturn", "1|@waitloaded 2", "1|@groups"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waitfp 600", "1|@histinfo", "1|@closescreen UIRedScreen", "1|@closescreen UIRedScreen",
           "1|@guestsquad", "1|@waitlineup 120", "1|@squadweapons", "2|@shot", "1|@screens",
           "1|@gsweapon " + ",".join(CHOSEN_WEAPONS), "1|@waitscreen UIArmory_Loadout 30", "3|@shot", "1|@fequip",
           "1|@shot", "1|@waitsquadedit 60", "2|@shot", "1|@squadweapons", "1|@gsdrop", "1|@waitsquadedit 60",
           "2|@squadweapons", "2|@shot", "1|@ftab utility", "1|@fequip", "1|@waitsquadedit 60", "2|@squadweapons",
           "2|@shot", "1|@closescreen UIArmory_Loadout", "3|@shot", "1|@screens",
           "1|@waitfp 300", "1|@gsloadout", "1|@waitscreen UIArmory_Loadout 30", "1|@ftab utility",
           f"1|@gsequip {RACE_ITEM}", "1|@waitsquadedit 120", "2|@squadweapons", "2|@shot",
           "1|@closescreen UIArmory_Loadout", "1|@waitfp 300", "1|@histinfo", "1|@signal", "1|@waittactical",
           "1|@waitwatching", "1|@groups"],
    }, normal_graphics=True, timeout=1500))
    print(f"screenshots: {result.shots}")
    print("guest frames dropped: " + "; ".join(re.findall(r"squad edit: dropped frame ([^\r\n]*)", result.logs.get("B", ""))))
    result.check(
        expect={"A": ["squad edit received: player 1 seq 1", "squad edit applied: player 1 seq 1",
                      "squad edit applied: player 1 seq 2", "squad edit applied: player 1 seq 3",
                      "squad select redrawn after the edits of 1 soldier(s)", "waitsquadedit applied",
                      "waitsquadedit refused", "give prompt answered: given",
                      "squad select launch: no preview waits for an answer", "split moved=3"],
                "B": ["guestsquad opened=True", "guest squad select: opened for mission", "gsweapon: soldier",
                      "edit screen UIArmory_Loadout opened in the guest's Squad Select: its changes go to the host",
                      "squad edit sent: player 1 seq 1", "optimistic: equip seq 1 shown in frame",
                      "optimistic: rolled back", "squad edit landed: seq 1", "waitsquadedit landed",
                      "squad edit landed: seq 2", "squad edit landed: seq 3", "waitsquadedit refused"]},
        forbid={"A": ["squad select: control lent to player", "squad select: dialog up", "baton prompt", "gsequip: no",
                      "gsweapon failed", "DESYNC", "waitsquadedit TIMEOUT", "give prompt answered: kept"],
                "B": ["baton requested", "guest closed", "Accessed None 'PRES'", "gsdrop: no", "gsequip: no",
                      "fdrive: @ftab utility failed", "fdrive: @fequip failed", "not drawn",
                      "with no announcement before it", "DESYNC", "resync requested", "waitsquadedit TIMEOUT"]},
        match={"A": [r"squad slot 1 -> player 1 .*squadOwners=0111"]},
        also=edit_problems(result.logs) + optimism_problems(result.logs) + host_screen_problems(result.logs.get("A", ""))
        + launch_give_problems(result.logs) + wait_dialog_problems(result.logs.get("B", "")))


# the question Launch asks for a strip that still previews a player (CoopSlotGive.Ask)
LAUNCH_ASKED = re.compile(r"give prompt: soldier (\d+) in squad slot 1 to player 1 before the launch")


def launch_give_problems(logs: dict[str, str]) -> list[str]:
    """The host's Launch asked once about the soldier of squad slot 1, whose strip previewed Bob, and the answer Give
    handed it over before the launch: in the mission both copies' last @groups hold the soldier in the group Bob plays."""
    asked = LAUNCH_ASKED.findall(logs.get("A", ""))
    if len(asked) != 1:
        return [f"A: Launch asked {len(asked)} times about the soldier of squad slot 1, not once"]
    found = []
    for tag in ("A", "B"):
        dumps = group_dumps(logs.get(tag, ""))
        if not dumps or not in_group(dumps[-1], asked[0], 1):
            found.append(f"{tag}: soldier {asked[0]} is not in a group of player 1 in the mission")
    return found


def shot_count_problems(tag: str, log: str, number: int, pattern: str, count: int) -> list[str]:
    """The copy's shot NUMBER (from 1) logs exactly COUNT lines that match PATTERN (case-blind)."""
    shots = log.split("CoopContent: shot taken")[1:]
    if len(shots) < number:
        return [f"{tag}: {len(shots)} shots, shot {number} is missing"]
    found = len(re.findall(pattern, shots[number - 1], re.I))
    return [] if found == count else [f"{tag}: shot {number} has {found} lines of {pattern}, not {count}"]


def handover_problems(logs: dict[str, str]) -> list[str]:
    """The host gave the soldier of its squad slot 1 to Bob (the click on the strip's arrow only previewed it, the question's
    answer handed it over: one change in its log). Bob's strips, his squad panel and the host's strips agree on three
    soldiers of his, and the edit Bob sent next is of that soldier."""
    a, b = logs.get("A", ""), logs.get("B", "")
    given = re.findall(r"soldier (\d+) -> player 1\b", a)
    sent = re.search(r"squad edit sent: player 1 seq 1 soldier (\d+) ", b)
    found = []
    if len(re.findall(r"squad slot 1 -> player ", a)) != 1:
        found.append(f"A: {len(re.findall('squad slot 1 -> player ', a))} owner changes of squad slot 1, not 1 (the preview changes nothing)")
    if not given or not sent or given[-1] != sent[1]:
        found.append(f"B: its edit is of soldier {sent and sent[1]}, the host gave soldier {given[-1:]}")
    # the host's strips after the answer (its shot 3), Bob's panel (his shot 1) and strips (2)
    found += shot_count_problems("A", a, 3, r"drawn CoopSlotOwner\d on UISquadSelect: .*BOB", 3)
    found += shot_count_problems("B", b, 1, r"drawn CoopSquadRow\d on CoopHUDScreen: .*Bob", 3)
    found += shot_count_problems("B", b, 2, r"drawn CoopSlotOwner\d on CoopGuestSquadSelect: BOB", 3)
    return found


def test_slot_handover(play):
    # Q93: the owner strip of a filled Squad Select slot is the soldier's owner. Its arrows only preview (the strip
    # reads "< BOB GIVE >", nothing else changes), and the click on GIVE opens the game's question; its answer
    # hands the soldier over once. Four soldiers, squad slots 1-2 the host's, 3-4 Bob's (@tagsquad). The host previews
    # Bob for the soldier of squad slot 1 (@squadowner 1 next), clicks GIVE (@squadowner 1 give) and answers Give
    # (@dialogok). Bob's squad panel on the Avenger shows three soldiers of his, his own Squad Select shows three strips
    # of his, and the first soldier of his in the squad (the given one) takes a utility item: the edit is of the given
    # soldier and the host applies it. Shots: the host's preview, the question, and the host after the answer; Bob's
    # panel, his Squad Select, and his Squad Select after the edit.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + ["1|@geoscape", "1|@screens"] + OPEN_MISSION
        + ["1|@squadowner 1 next", "2|@shot", "1|@squadowner 1 give", "2|@shot", "1|@dialogok", "2|@shot",
           "1|@squadweapons", "1|@sendfp", "1|@histinfo", "1|@waitsquadedit 300", "2|@squadweapons", "2|@shot",
           "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waitfp 600", "1|@histinfo", "1|@closescreen UIRedScreen", "1|@closescreen UIRedScreen", "2|@shot",
           "1|@guestsquad", "1|@waitlineup 120", "2|@shot", "1|@gsloadout", "1|@waitscreen UIArmory_Loadout 30",
           "1|@ftab utility", "1|@fequip", "1|@waitsquadedit 60", "2|@squadweapons", "1|@closescreen UIArmory_Loadout",
           "2|@shot", "1|@waitfp 300", "1|@histinfo"],
    }, normal_graphics=True, timeout=1200))
    print(f"screenshots: {result.shots}")
    result.check(
        expect={"A": ["give prompt: soldier", "give prompt answered: given", "squad edit applied: player 1 seq 1"],
                "B": ["guestsquad opened=True", "squad edit sent: player 1 seq 1", "squad edit landed: seq 1"]},
        forbid={"A": ["give prompt answered: kept", "squad edit refused", "baton prompt"],
                "B": ["baton requested", "squad edit refused", "Accessed None 'PRES'"]},
        match={"A": [r"squad slot 1 -> player 1 .*squadOwners=0111"]},
        also=handover_problems(result.logs)
        + shot_problems("A", result.logs.get("A", ""), [
            ([r"shot: drawn CoopSlotOwner\d on UISquadSelect: < +[A-Z]+ GIVE +>"], []),
            ([r"shot: screens .*UIDialogueBox\(shown\)"], []),
            ([r"drawn CoopSlotOwner1 on UISquadSelect: "], [" GIVE >"])])
        + wait_dialog_problems(result.logs.get("B", "")))


def race_problems(logs: dict[str, str]) -> list[str]:
    """Two guests took the one PlatedVest: one edit landed and one was refused with "the item is gone"; the refused
    guest's change was undone on its screen with one negative sound, and its notice names the winner; the host's last
    "squad weapons" lines show exactly one soldier with the vest."""
    found = []
    landed = [tag for tag in ("B", "C") if "squad edit landed: seq 1" in logs.get(tag, "")]
    refused = [tag for tag in ("B", "C") if "squad edit refused by the host: seq 1 why=2" in logs.get(tag, "")]
    if len(landed) != 1 or len(refused) != 1 or landed == refused:
        found.append(f"landed on {landed}, refused on {refused}: expected one guest each")
    for tag in refused:
        notice = race_notice(landed[0] if landed else "")
        if notice not in logs.get(tag, "") or notice.replace("toast:", "toast shown:") not in logs[tag]:
            found.append(f"{tag}: no shown notice {notice!r}")
        found += squad_notice_problems(tag, logs[tag], notice.removeprefix("toast: "))
        if logs[tag].count(UNDO_SOUND) != 1:
            found.append(f"{tag}: {logs[tag].count(UNDO_SOUND)} undo sounds, not 1")
    for tag in landed:
        if "toast: Loadout change refused" in logs.get(tag, "") or UNDO_SOUND in logs.get(tag, ""):
            found.append(f"{tag}: the winner has a refusal notice or an undo sound")
    last = {}
    for m in SQUAD_WEAPONS.finditer(logs.get("A", "")):
        last[m[1]] = m
    holders = [unit for unit, m in last.items() if "PlatedVest" in m[5].split(",")]
    if len(holders) != 1:
        found.append(f"A: {len(holders)} soldiers hold the PlatedVest ({holders}), not 1")
    return found


REFUSED_AT = re.compile(r"^\[(\d+\.\d+)\] CoopSquad: squad edit refused by the host: seq 1 ", re.M)
TOAST_SHOWN_AT = re.compile(r"^\[(\d+\.\d+)\] CoopHUD: toast shown: (.*?)\r?$", re.M)
# the toast's box over the guest's Squad Select (CoopToastPanel.ShowInBox): the game's notices are off there
SQUAD_TOAST_BOX = "toast in the top box: the guest's Squad Select is open"


def squad_notice_problems(tag: str, log: str, text: str) -> list[str]:
    """The refusal's notice showed within a second of the refusal, in the box at the top while the guest's Squad Select
    was open: a shot taken over it (its screens line lists CoopGuestSquadSelect) has the notice's text drawn."""
    refused = REFUSED_AT.search(log)
    shown = [float(at) for at, line in TOAST_SHOWN_AT.findall(log) if line == text]
    if not refused or not shown or not 0 <= shown[0] - float(refused[1]) <= 1.0:
        return [f"{tag}: the notice {text!r} showed at {shown[:1]}, not within a second of the refusal at "
                f"{refused and refused[1]}"]
    found = []
    if SQUAD_TOAST_BOX not in log[:log.find(f"toast shown: {text}")]:
        found.append(f"{tag}: no {SQUAD_TOAST_BOX!r} line before the notice")
    drawn = log.find(f"shot: drawn CoopToastText on CoopHUDScreen: {text}")
    screens = log.rfind("shot: screens ", 0, drawn)
    if drawn < 0 or screens < 0 or "CoopGuestSquadSelect(" not in log[screens:log.find("\n", screens)]:
        found.append(f"{tag}: no shot over the guest's Squad Select with the notice {text!r} drawn")
    return found


# the race's players (@playername)
RACE_NAMES = {"B": NAMES["B"], "C": "Cat"}


def race_notice(winner: str) -> str:
    return f"toast: Loadout change refused: {RACE_NAMES.get(winner, '?')} took that item first."


def test_guest_squad_race(play):
    # Two guests take the last single item at once (CoopSquadEdit's queue). Three players: the host's soldiers in squad
    # slots 1-2, player 1's in slot 3 and player 2's in slot 4 (@tagowners). The host adds one PlatedVest (a utility
    # item that is no infinite item; the AddItem cheat) and holds its queue (@holdsquadedits 1). Each guest opens its
    # own Squad Select, the loadout of its first soldier and the first utility slot (@ftab utility), and picks the
    # vest (@gsequip). Once the host's queue holds both edits (@waitsquadqueue 2) it applies them in the order they came
    # (@holdsquadedits 0): one guest gets the vest, the other a refusal that only it receives. The loser's change,
    # shown on its screen at once, is undone with the game's negative sound, and the refusal's notice names the winner:
    # "Loadout change refused: Bob took that item first." It shows within a second, while the loser's Squad Select is
    # still open, in the box at the top (the game's notices are off over Squad Select). Shots: each guest's loadout
    # after the answer (the refused one with the notice), each guest on the Avenger after it left its Squad Select, and
    # the host's Squad Select. The three copies agree (@sendfp / @waitfp, @histinfo).
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3",
              "1|@waitguests 2", "1|@waitloaded 2", "1|AddItem PlatedVest 1", "1|@singleitem PlatedVest", "1|@squad 4",
              "1|@tagowners 0 1 2 0",
              "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies", "1|@geoscape", "1|@screens"] + OPEN_MISSION
        + ["1|@holdsquadedits 1", "1|@squadweapons", "1|@sendfp", "1|@histinfo", "1|@waitsquadqueue 2",
           # the queue applies both edits in the step that lets it go, so @waitsquadedit (an edit after it) never
           # ended: run 20261209-123835-test_guest_squad_race-24zub4m7 waited out its 120 s
           "1|@holdsquadedits 0", "1|@waitsquadapplied 1 60", "1|@squadweapons", "2|@shot", "1|@screens", "1|@sendfp",
           "1|@histinfo"],
        "B": [NAME_STEP["B"]] + guest_with_slot(1) + race_guest(),
        "C": [f"1|@playername {RACE_NAMES['C']}"] + guest_with_slot(2) + race_guest(),
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    result.check(
        expect={"A": ["squad edit received: player 1 seq 1", "squad edit received: player 2 seq 1",
                      "squad edit applied: player", "squad edit refused: player"],
                "B": ["guestsquad opened=True", "squad edit sent: player 1 seq 1"],
                "C": ["guestsquad opened=True", "squad edit sent: player 2 seq 1"]},
        forbid={"A": ["squad select: control lent to player", "baton prompt", "waitsquadedit TIMEOUT"],
                "B": ["baton requested", "Accessed None 'PRES'"], "C": ["baton requested", "Accessed None 'PRES'"]},
        also=race_problems(result.logs))


def guest_with_slot(slot: int) -> list[str]:
    return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy"]


def race_guest() -> list[str]:
    return ["1|@waitfp 600", "1|@histinfo", "1|@closescreen UIRedScreen", "1|@closescreen UIRedScreen",
            "1|@guestsquad", "1|@waitlineup 120", "1|@gsloadout", "1|@waitscreen UIArmory_Loadout 30",
            "1|@ftab utility", "1|@gsequip PlatedVest", "1|@waitsquadedit 120", "1|@shot",
            # the guest's Avenger view comes back some seconds after its Squad Select closes; the shot shows it
            "1|@closescreen CoopGuestSquadSelect", "10|@shot",
            "1|@screens", "1|@waitfp 300", "1|@histinfo"]


def host_screen_problems(log: str) -> list[str]:
    """The host's last @screens line, after the edit: Squad Select with no dialog over it."""
    stacks = re.findall(r"CoopHarness: screens ([^\r\n]*)", log)
    if not stacks or "UISquadSelect" not in stacks[-1] or "UIProgressDialogue" in stacks[-1]:
        return [f"A: the last screens line is not Squad Select without a dialog: {stacks[-1] if stacks else None}"]
    return []


def clock_problems(log: str) -> list[str]:
    """The host's @time lines (its Geoscape clock) in log order: the guest's scan, the host's own scan, then the lend.
    The clock never goes back, the scans move it forward, and the lend's samples stand at the host's last time."""
    lent = log.find("squad select: control lent to player 1")
    if lent < 0:
        return ["A: no lend"]
    times = [(m.start(), tuple(map(int, m.groups()[:4]))) for m in HOST_TIME.finditer(log)]
    before = [t for at, t in times if at < lent]
    during = [t for at, t in times if at > lent]
    print(f"host clock before the lend: {before}; from the lend on: {during}")
    found = [f"A: the host's clock went back from {a} to {b}" for (_, a), (_, b) in zip(times, times[1:]) if b < a]
    if len(before) < 6 or len(during) < 4:
        found.append(f"A: {len(before)} @time lines before the lend and {len(during)} from it on, not 6 and 4")
    elif not before[0] < before[-1]:
        found.append(f"A: the scans did not move the clock: {before[0]} to {before[-1]}")
    return found


def test_squad_lend_clock(play):
    # The host's clock across a lend after scans. The guest holds control and scans on its Geoscape while the host
    # watches (the host's clock follows the guest's); the guest gives control back, and the host runs its clock 6 days
    # at scan speed (@geotime), clicking away the alerts those days bring: a Guerrilla Op's alert in them stops a scan
    # started with the Scan button. Then the host opens Squad Select and the guest's loadout request gets control lent.
    # While the guest has control the host's Geoscape is under Squad Select and watches (CoopGeoWatch.GuestTick); the
    # host's clock never goes back at any @time line, and the lend's lines stand at the host's last time. The host takes
    # control back with the dialog's button.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + SCAN_HOST + SQUAD + [REPLACED]
        + ["1|@geoscape", "1|@scanlength 10", "1|@time", "1|@grant", "1|@waitnobaton", "1|@waitholderscan 120",
           "3|@time", "2|@time", "1|@waitbaton", "2|@time", "1|@geotime 144", "2|@time"] + OPEN_MISSION
        + ["1|@time", "1|@squadshown", "1|@sendfp", "1|@waitnobaton", "2|@time", "2|@time", "2|@time", "1|@cancelwait",
           "1|@waitbaton", "2|@time", "2|@time", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@geoscape", "1|@waitbaton", "2|@scankey", "1|@waitscanning 60", "4|@time", "2|@time", "1|@scankey",
           "2|@time", "1|@grant", "1|@waitnobaton", "1|@waitfp 600", "1|@hud", "3|@clickrow CoopSquadList button",
           "1|@waitbaton",
           "2|@time", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo"],
    }, timeout=1500))
    a = result.logs.get("A", "")
    result.check({
        "A": ["geoscape: watching the Geoscape of the player in control", "squad select: control lent to player 1",
              "squad select: control back from player 1"],
    }, also=clock_problems(a))


# the host's lines when it is back on the Avenger after a mission (CoopLink.HostBackOnAvenger), when its server reopens
# there, and when its guests have acknowledged the campaign (CoopTacticalNet)
RETURNED = "host: back on the Avenger; the server reopens in"
REOPENED = "host: back on the Avenger: server reopened"
CAMPAIGN_ACKED = "guests have the campaign: telling them to enter the Avenger"
# the guest's line when its quiet leave of the mission map begins (CoopLink.StartQuietLeave)
QUIET_LEAVE = "guest: leaving the mission map for the main menu in"
# the first mission's story movie, and the lines of a story movie that plays on every machine (CoopSharedMovie): its
# start and its end on one machine, with the PC's clock (ms of the day: the lab's copies share it), and its end on every
# machine as one machine sees it
WELCOME = "CIN_TP_WelcomeResistance"
MOVIE_START = re.compile(r"shared movie \d+: (\S+) starts now, wall=(\d+) ")
MOVIE_END = re.compile(r"shared movie \d+: (\S+) ended here after (\d+) ms, wall=(\d+);")
MOVIE_OVER = re.compile(r"shared movie \d+: (\S+) is over on every machine \([^)]*\), wall=(\d+):")
DAY_MS = 86_400_000


def wall_gap(a: int, b: int) -> int:
    """ms from wall time a to wall time b (ms of the day), across midnight too."""
    return (b - a) % DAY_MS


def movie_problems(logs: dict[str, str], bink: str, skew_ms: int) -> list[str]:
    """The story movie started once on each copy of logs, at one moment: the start times differ by less than skew_ms."""
    starts = {tag: [int(wall) for b, wall in MOVIE_START.findall(text) if b == bink] for tag, text in logs.items()}
    found = [f"{tag}: {bink} started {len(walls)} times, not once" for tag, walls in starts.items() if len(walls) != 1]
    if found:
        return found
    walls = sorted(w[0] for w in starts.values())
    skew = min(wall_gap(walls[0], walls[-1]), wall_gap(walls[-1], walls[0]))
    print(f"{bink} start skew: {skew} ms ({starts})")
    return [] if skew < skew_ms else [f"{bink} started {skew} ms apart; expected under {skew_ms} ms ({starts})"]


def skip_problems(host: str, guest: str, bink: str) -> list[str]:
    """The guest skipped the movie early, and its game went on only after the host's movie ended: a skip is local."""
    ends = {key: [(int(ms), int(wall)) for b, ms, wall in MOVIE_END.findall(text) if b == bink]
            for key, text in (("A", host), ("B", guest))}
    over = [int(wall) for b, wall in MOVIE_OVER.findall(guest) if b == bink]
    if not ends["A"] or not ends["B"] or not over:
        return [f"no end of {bink} on each copy, or no end on every machine for B ({ends}, {over})"]
    (host_ms, host_end), (guest_ms, _) = ends["A"][0], ends["B"][0]
    print(f"{bink}: A played {host_ms} ms, B {guest_ms} ms; B went on {wall_gap(host_end, over[0])} ms after A's end")
    return ([] if guest_ms < 30_000 else [f"B played {bink} {guest_ms} ms: its skip did not end it"]) \
        + ([] if host_ms >= 90_000 else [f"A played {bink} {host_ms} ms: B's skip ended it there too"]) \
        + ([] if wall_gap(host_end, over[0]) < 60_000 else [f"B went on {wall_gap(host_end, over[0])} ms after A's end"]) \
        + ([] if wall_gap(host_end, over[0]) < wall_gap(over[0], host_end) else ["B went on before A's movie ended"])


def test_missionend(play):
    # the host wins the mission once the guest watches it (its second "CoopLoaded") and clicks through the
    # mission end; it closes the connection for the return, reopens it on the Avenger and sends the campaign;
    # the guest leaves the mission map for the main menu, reconnects and enters the Avenger with it. After the
    # loot screen the host's narrative starts the first mission's 98 s movie (CIN_TP_WelcomeResistance). The guest's
    # game freezes for 22 s once the host is back on the Avenger, so it reconnects after the movie would start (8 s
    # after the host's return in run 20261129-162821-test_missionend-u1ad2iit, 20 s in run
    # 20261201-235757-test_missionend-vo4_o6ww): the movie waits for it, and then for its acknowledgement of the
    # campaign, since the movie blocks the host's paced transfer (CoopNarrativeMgr): the guest has the campaign within
    # 45 s of the host's return (the 22 s freeze and a join's 14 s p90 in the lab; 124 s median in the three runs of
    # 2026-12-04 to 07, where the movie started as the guest came back). Then the movie plays on both machines at one
    # moment (CoopSharedMovie): the starts are under 100 ms apart (the spike measured 3-6 ms). The guest's player
    # presses Escape 10 s after the start came: its movie ends, and it waits on the black screen that names the host
    # (shot) until the host's movie ends. The host's movie plays in full. Neither game takes the other's silence for a
    # freeze (CoopHeartbeat). The scenario keeps its cutscenes for that movie. The guest's quiet leave of the mission
    # map takes its QuietLeaveSeconds (1 s) and a fast tick, not the 2.0 s it took on the one-second tick (p90 of 277
    # leaves). The server reopens within 5 s of the host's return: ReturnReopenDelay (1 s) and the Avenger's load after
    # it (3.4 s median, 4.0 s p90 past the delay in 930 returns with 5 s), not the 8.5 s median of those returns.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@waitmovieover", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitstrategy", "1|@waitscreen CoopMovieWaitScreen 600", "2|@shot",
                      "1|@waitmovieover", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "A", RETURNED, 22)], keys=[("B", f"{WELCOME} starts here in", 10, "escape")], timeout=1200,
        cutscenes=True))
    print(f"screenshots: {result.shots}")
    a, b = result.logs["A"], result.logs.get("B", "")
    acked, movie = a.rfind(CAMPAIGN_ACKED), a.find(f"{WELCOME} starts on every machine at one moment")
    order = [] if 0 <= acked < movie else ["A: the movie started before the guest had the campaign"]
    result.check({
        "A": ["host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "host: back on the Avenger; the server reopens in 1 s",
              "host: back on the Avenger: server reopened; waiting for guests [1]",
              "host: guests back [1] of [1] : sending the campaign",
              CAMPAIGN_ACKED],
        "B": ["the host is going back to the Avenger; the connection closes until it is there",
              "guest: leaving the mission map now", "guest: reconnected, given player 1",
              "heartbeat: player 0: a cutscene"],
    }, forbid={"A": ["heartbeat: no word from", "starts without the mission's guests", "starts without the players not ready"],
               "B": ["Accessed None 'PRES'", "Connection timed out after", "heartbeat: no word from",
                     "plays on this machine alone"]},
        match={"A": [r"narrative: movie CIN_TP_WelcomeResistance waits up to \d+ s for the mission's guests",
                     r"narrative: movie CIN_TP_WelcomeResistance starts: the mission's guests have the campaign after \d+ s",
                     r"shared movie \d+: every player is ready after \d+ ms",
                     r"shared movie \d+: .+ ended it after \d+ ms; still watching: .+"],
               "B": [rf"shared movie \d+: {WELCOME} starts here in \d+ ms, on every machine at one moment",
                     r"shared movie \d+: the wait screen shows: .+ is still watching the cutscene\.",
                     r"shot: drawn CoopMovieWaitText on CoopMovieWaitScreen: .+ is still watching the cutscene\.",
                     rf"shared movie \d+: {WELCOME} is over on every machine"]},
        also=order + movie_problems({"A": a, "B": b}, WELCOME, 100) + skip_problems(a, b, WELCOME)
        + span_problems("A", a, RETURNED, CAMPAIGN_ACKED, 45)
        # The 1 s reopen timer runs while the host streams the Avenger in, and that load stalls the game 2-4 s
        # (runs 0mg81w_c 3.64 s, sx2jj7ov 3.25 s, y2rsg0hs 5.20 s); a ReturnReopenDelay of 5 s gives 7.2-9.1 s.
        + span_problems("A", a, RETURNED, REOPENED, 6.5)
        + span_problems("B", b, QUIET_LEAVE, "guest: leaving the mission map now", 1.5))


def test_mission_guestends(play):
    # the mission ends on the guest's turn (@winmission on the guest: what the map's scripts do when the guest's
    # soldiers complete the objective or kill the last enemy). The guest hands its frames, the end among them,
    # to the host; the host runs the mission end as if it had ended there, and both go back to the Avenger as
    # in test_missionend. Back on the Avenger the host's side view shows the rooms, not the Avenger's cap, the roof the
    # after-action cinematic shows (@shot).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@passturns",
                                     "1|@waitpostmission", "1|@waitloaded 3", "2|@dismiss", "2|@shot", "1|@sendfp",
                                     "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@winmission", "1|@waitstrategy", "1|@waitfp 600",
                      "1|@histinfo"],
    }, timeout=1200))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["mission ended on player 1's turn: running its end here",
              "host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "afteraction: continue from the mission-end drop-ship",
              "guests have the campaign: telling them to enter the Avenger", "shot taken"],
        "B": ["mission ended on this machine's turn: frames sent to the host",
              "guest: leaving the mission map now", "guest: reconnected, given player 1"],
    }, forbid={"A": ["shot: drawn AvengerCap"],
               "B": ["Accessed None 'PRES'", "UICombatLose_0", "EndTacticalGame: Start of Begin Block"]})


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
                      "1|" + obj, "2|@endturn", "1|@waitturn 2", "2|@endturn", "1|@passturns", "1|@waitstrategy",
                      "1|@waitsynced", "1|@histinfo", "1|" + obj, "1|@objlisteners"],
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


# The Plaza Gatecrasher autosave of a live co-op game ("save_AUTOSAVE- Campaign 9, Mission 1, Turn 9", 2026-12-06): its
# event manager holds none of the listeners the mission's state objects registered as the mission began. The host had
# received the history of a guest that joined the running mission, and with it the guest's event manager
# (CoopListenerRepair). Frozen: no test makes it. To make it again, put that save in <workspace>\fixtures\ under this
# name, with a fixture.json that names its file ("file").
GATECRASHER = "gatecrasher-plant"
# a round toward the plant: the soldier the plant is offered to plants; else the soldier nearest the monument with
# action points walks to one of its interaction tiles, and every soldier gets 2 points more. The save's planter stands
# 2 tiles from the monument: it walks there in the first round and plants in the second (run
# 20261210-202457-gatecrasher-control-reload-0dulapsl).
PLANT_ROUND = ["1|@goobj xcom",
               "5|@giveap xcom 2"]  # the walk's visuals; no step waits for a move to end


def test_gatecrasher_plant(play):
    # One copy loads the save (its guest stays away: Start without). The load registers the lost listeners again
    # (CoopListenerRepair.RepairListeners): the monument's 'ObjectInteraction' listener is there before the plant,
    # the plant fires the map's Kismet event (SeqEvent_OnInteractiveObjectInteracted), and the objective line "Plant
    # X4 charges on the monument" completes, on the list and in the HUD. Without the repair the plant fired nothing,
    # and the mission never ended (the run above).
    if fixtures.load(GATECRASHER) is None:
        pytest.skip(f"no fixture {GATECRASHER} in {fixtures.root()}: the comment above this test says how it is made")
    result = play(Scenario({
        "A": ["1|@port {port}", "1|@loadfile {fixture}", "1|@waittactical", "1|@waitmaploaded", "1|@startwithout",
              "1|@waitmyturn", "1|@closescreen CoopHostScreen", "1|@objlist"] + PLANT_ROUND * 3
             # the plant's Kismet (its matinee, the objective line) runs in the frames after the interaction
             + ["15|@objlist", "1|@histinfo"],
    }, fixtures={"A": GATECRASHER}, timeout=600, normal_speed=True, red_screens=False))
    result.check({"A": ["objlist object=895 used=0/1 hacked=false listener=true"]}, match={"A": [
        r"listener repair after loading the mission: effects repaired=\d+ ability listeners repaired=\d+ "
        r"object listeners repaired=[1-9]",
        r"goobj use Interact_PlantBomb unit=\d+ .*submitted=true",
        r"objlist kismet SeqEvent_OnInteractiveObjectInteracted events=1 enabled=\d+ fired=1",
        r"objlist line complete=true .*label=Plant X4 charges on the monument",
        r"objlist hudline complete=true .*label=Plant X4 charges on the monument"]})


# A kismet game state finds its sequence op by name in the plot's package, which holds every parcel level. On a
# SabotageTransmitter mission, the transmitter's start matinee (BP_PsionicTransmitter's SeqAct_PlayGameStateMatinee_0)
# can resolve to the op of that name in the Slums parcel md_Propaganda_Park_01: a level designer's test shot,
# "statuecam" (14 s), with no base actor. X2Action_PlayMatinee gives a matinee a camera only when it has a base, and
# advances it (UpdateMatinee) only through that camera, so without CoopAction_PlayMatinee, which stops such a matinee
# at once, the action never ends and the first turn never comes. The forcing steps make the mission of the hangs the
# soaks met: a SabotageTransmitter Guerrilla Op on Plot_SLM_Guerilla_MdObj_Overpass, its layout trying the park parcel
# first. @actionwatch logs each matinee's kismet frames and the events of its sequence.
PARK = ["1|@forcemission SabotageTransmitter", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
        "1|@forceplot Plot_SLM_Guerilla_MdObj_Overpass", "1|@forceparcel md_Propaganda_Park_01",
        "2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@actionwatch 300", "1|@missionstart"]
# the statuecam matinee's action on this copy, as @actionwatch saw it, and as CoopAction_PlayMatinee stopped it. The
# watch looks 5 times a second, and the stopped action can end between two looks: the stop line alone, 0.11 s after the
# intro's skip (run 20261210-050643-test_parkmatinee_solo-9kxxi7bn, Launch-A.log:706; also run
# 20261209-194530-test_parkmatinee_solo-1ffhfwto). The watch's line came 0.05 s before the stop in run
# 20261210-003244-test_parkmatinee_solo-fbo4flnf.
PARK_MATINEE = ("actionwatch matinee plays statuecam", "matinee statuecam has no camera")
MATINEE_STOPPED = "has no camera: stopped without playing"
MATINEE_TIMEOUT = "detected a time out, which will likely result in a hang!"


def assert_park_matinee(result, key: str) -> None:
    """The forced layout put the park parcel on the map: its matinee started on this copy."""
    assert any(line in result.logs[key] for line in PARK_MATINEE), f"{result.outdir}: {key} started no statuecam matinee"


def test_parkmatinee_solo(play):
    # single player with the mod loaded: the first turn comes
    result = play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "1|@squad 4"] + PARK
                                 + ["1|@waitmyturn", "1|@histinfo"]}, timeout=900))
    result.check({"A": [MATINEE_STOPPED]}, forbid={"A": [MATINEE_TIMEOUT]})
    assert_park_matinee(result, "A")


def test_parkmatinee(play):
    # co-op: the host's first turn, then the guest's on the same map; the fingerprint barrier is in the guest's second
    # turn
    result = play(Scenario({
        "A": HOST + ["1|@squad 4", "1|@tagsquad"] + PARK + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn",
                                                           "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@actionwatch 300", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn",
                      "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    result.check({"A": [MATINEE_STOPPED]}, forbid={"A": [MATINEE_TIMEOUT], "B": [MATINEE_TIMEOUT]})
    assert_park_matinee(result, "A")


# the guest's soldier an Armory opened (@gsarmory), and each copy's "squad weapons" lines of the guest's soldiers with
# the upgrades on their primary weapon (CoopGuestSquadSteps)
OWN_ARMORY = re.compile(r"gsarmory: soldier (\d+)")
UPGRADES = re.compile(r"squad weapons: (\d+)/1 primary=\S* armor=\S* utility=\S* upgrades=(\S*)")


def upgrade_problems(logs: dict[str, str]) -> list[str]:
    """The guest's soldier holds one upgrade on both copies after the lend: none in the line before it (the guest's
    first @squadweapons), the same one in each copy's last line of that soldier (the screen attaches the first upgrade of
    its list; the HQ has others)."""
    opened = OWN_ARMORY.search(logs.get("B", ""))
    if not opened:
        return ["B: no Armory opened for a soldier of its own"]
    found = []
    after = {}
    for tag in ("A", "B"):
        lines = [m[2] for m in UPGRADES.finditer(logs.get(tag, "")) if m[1] == opened[1]]
        if len(lines) < 2:
            found.append(f"{tag}: {len(lines)} squad weapons lines of soldier {opened[1]}, not 2 or more")
        elif lines[0] or not lines[-1]:
            found.append(f"{tag}: soldier {opened[1]}'s upgrades were [{lines[0]}] before and [{lines[-1]}] after")
        else:
            after[tag] = lines[-1]
    if len(after) == 2 and after["A"] != after["B"]:
        found.append(f"the copies disagree on soldier {opened[1]}'s upgrades: {after}")
    return found


def test_guest_upgrade(play):
    # A weapon upgrade stays a control edit (CoopSquadLend): the guest has the game's own Squad Select there (no
    # @squadkind), so it has no Loadout button for a soldier and no Squad Select of its own open. The host adds a
    # weapon upgrade to the HQ inventory, has the Modular Weapons (@upgradeready) and opens Squad Select, squad slots
    # 3-4 the guest's (@tagsquad). The guest opens the Armory of its first soldier in the squad (@gsarmory; the
    # main menu is no edit screen) and its weapon upgrade screen (@fopen weaponupgrade): CoopEditGate asks for
    # control, the host's Squad Select lends it at once under its dialog, and the guest attaches the upgrade (@fupgrade). It closes both screens: control
    # comes back to the host with the change. The soldier's primary weapon holds the upgrade on both copies (the
    # "squad weapons" lines, the fingerprints agree). Shots: the guest's weapon upgrade screen after the upgrade, the
    # host's Squad Select after control came back (normal graphics: the Armory is a 3D screen).
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + ["1|AddItem CritUpgrade_Bsc 1", "1|@upgradeready"] + SQUAD
        + ["1|@geoscape", "1|@screens"] + OPEN_MISSION
        + ["1|@squadweapons", "1|@sendfp", "1|@histinfo", "1|@waitnobaton", "2|@screens", "1|@waitbaton", "2|@squadweapons", "2|@shot", "1|@screens",
           "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waitfp 600", "1|@closescreen UIRedScreen", "1|@closescreen UIRedScreen", "1|@histinfo",
           "1|@squadweapons", "2|@gsarmory", "1|@fopen weaponupgrade", "1|@waitbaton", "2|@fupgrade", "2|@shot",
           "1|@squadweapons", "1|@closescreen UIArmory_WeaponUpgrade", "1|@closescreen UIArmory_MainMenu",
           "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo"],
    }, normal_graphics=True, timeout=1200))
    print(f"screenshots: {result.shots}")
    result.check(
        expect={"A": ["upgradeready: modular weapons", "squad select: control lent to player 1",
                      "squad select: dialog up: Bob is changing", "squad select: control back from player 1"],
                "B": ["gsarmory: soldier", "fdrive: fupgrade top=UIArmory_WeaponUpgrade"]},
        forbid={"A": ["baton prompt: player 1 asks"],
                "B": ["squad edit sent:", "opened in the guest's Squad Select", "guestsquad opened", "Accessed None 'PRES'"]},
        also=upgrade_problems(result.logs))


# The pause menu's Co-op item, then its Assign soldiers row, which opens the assign screen (CoopAssignScreen)
ASSIGN_OPEN = ["1|@pausemenu", "1|@pausepick Co-op", "1|@coopaction assign", "1|@waitscreen CoopAssignScreen 10"]
ASSIGN_TITLE = r"shot: drawn CoopAssignTitle on CoopAssignScreen: ASSIGN SOLDIERS / "
ASKED = re.compile(r"assign prompt: soldier (\d+) to player (\d)\b")
CANCELED = re.compile(r"mission assign: unit (\d+) stays with player 0, its request is canceled")
QUEUED = re.compile(r"mission assign: unit (\d+) (.+?) -> player \d at the next XCOM turn")
APPLIED = re.compile(r"mission assign: soldier (\d+) .+? -> player (\d)\b")
REGROUPED = re.compile(r"regroup unit=(\d+) owner=(\d) from=\d+ to=\d+")


def assign_pick(soldier: int, player: int) -> list[str]:
    """Two clicks on the assign screen: the soldier at one row of its list, then the player at one row of the list's
    next step."""
    return [f"1|@clickrow CoopAssignList {soldier}", f"1|@clickrow CoopAssignList {player}"]


def assign_rows(*who: str) -> list[str]:
    """The lines a shot of the assign screen's soldiers logs: row N reads who plays soldier N, and nothing after it."""
    return [rf"shot: drawn CoopAssignRow{n} on CoopAssignScreen: [^\r\n]* \| {re.escape(text)}\r?(?:\n|$)"
            for n, text in enumerate(who)]


def group_dumps(log: str) -> list[str]:
    """What each @groups step of a copy logged, from its "order 0" line on."""
    return ["order 0 id=" + dump for dump in log.split("order 0 id=")[1:]]


def in_group(dump: str, unit: str, owner: int) -> bool:
    """The dump has an XCom group with the soldier in it, owned by the player who plays that group."""
    return bool(re.search(rf"group team=eTeam_XCom prio=\d+ members=[^\n]* {unit}/{owner} [^\n]*runBy={owner}\b", dump))


def assign_problems(logs: dict[str, str], parts: list[dict[str, str]]) -> list[str]:
    """Ann's three questions are for soldier 1 (to Bob), soldier 4 (to Ann) and soldier 2 (to Bob, canceled after). The
    picks move nothing: Ann's groups after them and Bob's in his turn hold each soldier with its first player, and the
    first part of Ann's log (to the mark) has no change. The next XCom turn moves soldiers 1 and 4, in both machines'
    groups, with one line and one regroup each, and names who plays whom in a toast on both."""
    a, b = logs.get("A", ""), logs.get("B", "")
    before, after = parts[0].get("A", ""), parts[1].get("A", "")
    asked, canceled = ASKED.findall(a), CANCELED.findall(a)
    if [player for _, player in asked] != ["1", "0", "1"] or canceled != [asked[-1][0] if asked else ""]:
        return [f"A: the host answered the question for soldiers {asked} (for players 1, 0, 1) and canceled {canceled} (the last)"]
    to_bob, to_ann, kept = (unit for unit, _ in asked)
    dumps = {"A": group_dumps(a), "B": group_dumps(b)}
    found = [f"{tag}: {len(dumps[tag])} @groups steps, not 2" for tag in ("A", "B") if len(dumps[tag]) != 2]
    if found:
        return found
    # the picks: A's first step and B's first
    for tag, dump in (("A", dumps["A"][0]), ("B", dumps["B"][0])):
        found += [f"{tag}: soldier {unit} is not in a group of player {owner} before the next XCom turn"
                  for unit, owner in ((to_bob, 0), (to_ann, 1), (kept, 0)) if not in_group(dump, unit, owner)]
    # the next XCom turn: A's second step and B's second
    for tag, dump in (("A", dumps["A"][1]), ("B", dumps["B"][1])):
        found += [f"{tag}: soldier {unit} is not in a group of player {owner} in the next XCom turn"
                  for unit, owner in ((to_bob, 1), (to_ann, 0), (kept, 0)) if not in_group(dump, unit, owner)]
    applied, regrouped = dict(APPLIED.findall(after)), dict(REGROUPED.findall(after))
    if applied != {to_bob: "1", to_ann: "0"}:
        found.append(f"A: the soldiers that changed players at the next XCom turn are {applied}, not {to_bob} to 1 and {to_ann} to 0")
    found += [f"A: soldier {unit} is regrouped into {regrouped.get(unit)}'s group, not player {owner}'s"
              for unit, owner in ((to_bob, "1"), (to_ann, "0")) if regrouped.get(unit) != owner]
    found += [f"A: soldier {unit} changed players or groups before the next XCom turn"
              for unit in (to_bob, to_ann, kept) if unit in dict(APPLIED.findall(before)) or unit in dict(REGROUPED.findall(before))]
    if kept in regrouped:
        found.append(f"A: soldier {kept}, whose change was canceled, is regrouped")
    names = dict((unit, name) for unit, name in QUEUED.findall(a))
    toast = f"Soldiers assigned: Bob plays {names.get(to_bob)}. Ann plays {names.get(to_ann)}."
    found += [f"{tag}: no line {line!r}" for tag, text, line in (("A", a, "toast: " + toast), ("B", b, "toast shown: " + toast))
              if line not in text]
    return found


def test_mission_assign(play):
    # Ann gives soldiers to Bob in a running mission, from the pause menu's Co-op item: Assign soldiers (CoopAssignScreen).
    # The lab test covers what only the running game shows: the screen's rows and the game's question (UI and Flash
    # drawing), and the change at the XCom turn's begin on both machines (the history relay, the turn's groups).
    # The script tests cover who may give what to whom and the requests that go stale (CoopMissionAssign). The scenario
    # is its own: it needs per-player turns, a tagged squad, two rounds, and the pause menu in the host's turn.
    # Per-player turns, four soldiers (@tagsquad: soldiers 1-2 Ann's, 3-4 Bob's). In her first turn, once Bob watches the
    # mission (@waitwatchers), Ann opens the screen. Each pick gets the answer Give (@dialogok): soldier 1 for Bob,
    # soldier 4 for Ann, soldier 2 for Bob. A last pick of Ann for soldier 2 cancels that change. She ends her turn and
    # Bob plays his. The picks move nothing: Ann's @groups after them and Bob's in his turn hold each soldier with its
    # first player. The XCom turn that follows the aliens makes the changes (CoopMissionAssign.Apply, before the host's
    # group plays): soldiers 1 and 4 change groups, soldier 2 stays, both machines list the same groups, a toast on both
    # names who plays whom, and the fingerprints agree.
    # Shots of Ann: the soldiers, the game's question, the players of soldier 2 while its change waits, the soldiers with
    # two changes waiting, and the soldiers in her second turn.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitwatchers 1"] + ASSIGN_OPEN + ["2|@shot"]
        + assign_pick(0, 1) + ["1|@waitdialog to Bob?", "1|@shot", "1|@dialogok"]
        + assign_pick(3, 0) + ["1|@waitdialog to Ann?", "1|@dialogok"]
        + assign_pick(1, 1) + ["1|@waitdialog to Bob?", "1|@dialogok"]
        + ["1|@clickrow CoopAssignList 1", "2|@shot", "1|@clickrow CoopAssignList 0", "2|@shot", "1|@groups", NEXT_PART,
           "1|@closescreen UIPauseMenu", "2|@endturn", "1|@waitmyturn", "1|@groups"] + ASSIGN_OPEN
        + ["2|@shot", "1|@closescreen UIPauseMenu", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@groups",
           "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200))
    print(f"screenshots: {result.shots}")
    result.check(
        {"A": ["assign screen: opened", "mission assign: 2 soldiers change players at this XCOM turn"]},
        forbid={"A": ["assign prompt answered: kept", "mission assign: refused", "mission assign: dropped"]},
        also=assign_problems(result.logs, split_parts(result.logs, 2))
        + shot_problems("A", result.logs.get("A", ""), [
            (assign_rows("Ann", "Ann", "Bob", "Bob") + [ASSIGN_TITLE + r"Pick a soldier to give to another player\."], []),
            ([r"shot: drawn DialogTitle on UIDialogueBox: Give .+ to Bob\?",
              r"shot: drawn DialogText on UIDialogueBox: Bob plays this soldier from the start of the next XCOM turn\. "
              r"Until then, Ann plays it\."], []),
            ([ASSIGN_TITLE + r"Who plays .+ from the start of the next XCOM turn\?",
              r"shot: drawn CoopAssignRow0 on CoopAssignScreen: Ann \| plays now - pick to cancel the change",
              r"shot: drawn CoopAssignRow1 on CoopAssignScreen: Bob \| next XCOM turn"], []),
            (assign_rows("Ann now, Bob next XCOM turn", "Ann", "Bob", "Bob now, Ann next XCOM turn"), []),
            (assign_rows("Bob", "Ann", "Bob", "Ann"), [])]))
