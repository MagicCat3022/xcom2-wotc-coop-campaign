"""A game that stops and starts again: the host quits and loads its save, a guest's game dies during its own
mission turn, at a mission's start or on its way back from a mission, guests quit on the Avenger and come back,
players go back to the main menu and play on in the same game process. A hosts, B (and C) join as guests.

The runner starts a copy's second process with Scenario(restart=...) once the first one has quit by itself
("@quit"), and with Scenario(rejoin=...) once it has killed the first one (like a crash). At the end of a run it
closes each game as the window's close button does.
"""
import re
import struct

import pytest

from coopkit.runner import Scenario
from tests.test_heartbeat import GUEST_SEES_LOAD, HOST_LOAD, HOST_LOADS, LOAD_JOIN
from tests.test_mission import (ANIMATION_DOWN, ANIMATION_UP, GUEST_WINDOW_SHOWN, LAUNCH, NAME_STEP, SQUAD, line_times,
                                second_window_problems, vis_problems)
from tests.test_guide import CLOSE_ALERTS
from tests.test_strategy import GUEST, HOST, HOST_FROM_PAUSE, PER_PLAYER

# the group of player 1's soldiers has the initiative, as a copy logs it with @groups; runBy: who plays it
GUEST_GROUP_ACTIVE = r"members=( \d+/1)+ runBy={} remote=false <- ACTIVE"
# the host's press of Take over now and the toasts it shows, with the log's seconds
TAKEOVER_TOASTS = re.compile(r"^\[(\d+\.\d+)\] CoopHUD: (Take over now pressed|toast shown: .*?)\r?$", re.M)


def takeover_toast_problems(key: str, text: str, guest: str) -> list[str]:
    """After the host's first Take over now, the first toast shown says within a second that the host plays the guest's
    soldiers, and no toast says that the guest is rejoining."""
    events = [(float(at), line) for at, line in TAKEOVER_TOASTS.findall(text)]
    pressed = next((at for at, line in events if line == "Take over now pressed"), None)
    if pressed is None:
        return [f"{key}: no Take over now pressed"]
    shown = [(round(at - pressed, 2), line.removeprefix("toast shown: "))
             for at, line in events if at >= pressed and line.startswith("toast shown: ")]
    expected = f"{guest} is away: you play for them"
    problems = []
    if not shown:
        problems.append(f"{key}: no toast after Take over now; expected {expected!r} within 1 s")
    elif shown[0][1] != expected or shown[0][0] > 1:
        problems.append(f"{key}: the first toast after Take over now: {shown[0][1]!r} after {shown[0][0]} s; expected"
                        f" {expected!r} within 1 s")
    problems += [f"{key}: {toast!r} shown {seconds} s after Take over now"
                 for seconds, toast in shown if toast in (f"{guest} is rejoining", f"{guest} is reconnecting...")]
    return problems


# the host's status line and the toasts it shows, with the log's seconds
HUD_LINES = re.compile(r"^\[(\d+\.\d+)\] CoopHUD: (status line|toast shown): (.*?)\r?$", re.M)
# "is reconnecting..." in the logs of runs before v0.2.10 (the offline replays)
CONNECTION_TOAST = re.compile(r"(.+) is (?:back|rejoining|reconnecting\.\.\.)$")
TOAST_SECONDS = 4    # CoopHUDScreen.TOAST_SECONDS
# A dropped guest's soldiers wait for it with no time limit: the host presses Take over now once its wait box says the
# guest dropped ("Bob dropped 0:03 ago. Their soldiers wait for them.").
TAKE_OVER = ["1|@waitline ago. Their soldiers wait", "0.5|@clickui CoopTakeOverButton"]


def wait_toast_problems(key: str, text: str) -> list[str]:
    """No toast says that a player is back or reconnecting while the status line shows a wait for that player: the
    wait's line says whether the player reconnects or loads the mission. A status line logged at a toast's time stamp
    came from the same refresh, after the toast."""
    events = [(float(at), kind, line) for at, kind, line in HUD_LINES.findall(text)]
    problems = []
    for i, (at, kind, line) in enumerate(events):
        toast = CONNECTION_TOAST.match(line) if kind == "toast shown" else None
        if not toast:
            continue
        until = min([at + TOAST_SECONDS] + [t for t, k, _ in events[i + 1:] if k == "toast shown"])
        shown_with = [next((s for t, k, s in reversed(events) if k == "status line" and t <= at), "(none)")]
        shown_with += [s for t, k, s in events[i + 1:] if k == "status line" and at < t < until]
        waits = [s for s in shown_with if f"Waiting for {toast[1]} to" in s or f"{toast[1]} is loading" in s or f"{toast[1]} dropped " in s]
        if waits:
            problems.append(f"{key}: {line!r} shown at {at:.2f} with the status line {waits[0]!r}")
    return problems


def _tags(text: str) -> list[str]:
    """The soldier owners of every "@tags" line in a log ("410=0 416=0 422=1 428=1")."""
    return [m.strip() for m in re.findall(r"tags count=\d+ map=\S+ units=(.*)", text)]


# A ProtectDevice Guerrilla Op on Plot_SLM_Guerilla_LgObj_Wash: the mission's creation spawns one ADVENT tower per
# tower tile, and a load of the mission map streams three copies of the tower on tile 31,27,5 (runs
# 20261130-001715-test_evac_rejoin, 20261130-011451-test_towercopies). The creation picks the tower tiles at random: it
# put a tower on 31,27,5 in 11 of 13 runs, with or without a fixed level seed.
WASH = ["1|@forcemission ProtectDevice", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
        "1|@forceplot Plot_SLM_Guerilla_LgObj_Wash"]
TOWERS = re.compile(r"towers actors=(\d+) unbound=(\d+) stale=(\d+) ids=(\S*) states=(\S*)")


def towers(text: str) -> list[dict]:
    """Every "@towers" line of a log, in order: the tower actors, how many name no state (unbound) or no interactive
    object (stale), the state each names, and the interactive-object states on the towers' tiles."""
    return [{"actors": int(actors), "unbound": int(unbound), "stale": int(stale),
             "ids": [int(i) for i in ids.split(",") if i], "states": [int(s) for s in states.split(",") if s]}
            for actors, unbound, stale, ids, states in TOWERS.findall(text)]


def tower_problems(key: str, loaded: list[dict], built: list[dict]) -> list[str]:
    """On the mission map as the last @towers line of a load (loaded) sees it, each tower names one of the tower states
    of the map as the mission built it (the first line of built), and no other state lies on the towers' tiles."""
    if not loaded or not built:
        return [f"{key}: no @towers line on the loaded map ({len(loaded)}) or on the map as built ({len(built)})"]
    got, want = loaded[-1], built[0]
    problems = []
    if got["unbound"] or got["stale"] or not set(got["ids"]) <= set(want["states"]):
        problems.append(f"{key}: the towers name states {got['ids']} ({got['unbound']} unbound, {got['stale']} stale),"
                        f" the tower states are {want['states']}")
    if got["states"] != want["states"]:
        problems.append(f"{key}: states {got['states']} on the towers' tiles, {want['states']} as built")
    return problems


def skip_without_copies(loaded: list[dict], built: list[dict]) -> None:
    """A run whose mission put no tower on a tile with copies (the load has no more tower actors than the map as
    built) shows nothing of the copies: it is skipped once its checks pass."""
    if loaded and built and loaded[-1]["actors"] <= built[0]["actors"]:
        pytest.skip(f"no tower copies: {loaded[-1]['actors']} tower actor(s) after the load, {built[0]['actors']} as built")


def test_saveload(play):
    # The host gives two soldiers to the guest, saves and quits; the guest goes back to the main menu and keeps
    # reconnecting. The runner starts the host again: it loads the save it made and hosts again by itself
    # (bAutoHostOnLoad) on the port set by @port; the guest rejoins and gets the campaign. Then a mission: the
    # host's group, the guest's group, the host's group again, then the guest's (fingerprint barrier there, as in
    # test_mission).
    result = play(Scenario({
        "A": HOST + ["1|@squad 4", "1|@tagsquad", "1|@tags", "1|@sendfp", "1|@save", "1|@quit"],
        "B": GUEST + ["1|@waitfp", "1|@tags", "1|@waitfp 600", "1|@tags", "1|@waittactical", "1|@waitmyturn",
                      "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, restart={
        "A": ["1|@port {port}", PER_PLAYER, "2|@loadfile {saved}", "1|@waitstrategy", "1|@histinfo", "1|@waitguests 1", "1|@tags",
              "1|@sendfp", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH
             + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
                "1|@histinfo"],
    }, timeout=1500))
    owners = _tags(result.logs.get("A1", ""))[-1:]
    also = [f"{key}: owners {seen} after the reload, {owners} before it"
            for key in ("A", "B") for seen in _tags(result.logs[key]) if [seen] != owners]
    result.check({
        "A1": ["tagged 4 half=2"],
        "A": ["load read ok=true",
              "host: co-op campaign loaded on the Avenger: hosting again", "partner joined: player slot 1 (wanted 1)",
              "guests have the campaign: telling them to enter the Avenger", "split moved=2",
              "handoff: switch sent, watching player 1", "'S TURN (player 1)"],
        "B": ["guest: lost the host", "guest: leaving the Avenger now", "guest: reconnected, given player 1",
              "entering the Avenger with the host's campaign", "loading the host's mission as a watcher:",
              "turn banner: YOUR TURN (player 1)", "handoff: switch sent, watching player 0"],
    }, forbid={"A": ["alien=0 lost="], "B": ["Accessed None 'PRES'"]},
       match={"A1": [r"save done slot=\d+ ok=true"], "B": [GUEST_GROUP_ACTIVE.format(1)]},
       also=(also if owners else ["A1: no @tags line"]) + result.reload_problems("A"))


def test_loadscreen(play):
    # A player's way back into a campaign: the main menu's Load screen and its top entry, the newest save. A save's ID
    # is its file's position in SaveData's name order, so with "save_Save 1xx" beside "save_Save 9x" the highest ID
    # names an older save; the screen sorts by time and loads the entry by its file name. The screen's times have
    # minutes only and it lists same-minute saves in any order: the save comes over 60 s after the game started, so no
    # other save in the copy's SaveData shares its minute.
    result = play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "61|@save", "1|@quit"]},
                           # the Load screen lists the saves some seconds after it opens; no step waits for its list
                           restart={"A": ["3|@loadscreen", "5|@loadscreenpick", "1|@waitstrategy", "1|@histinfo"]},
                           timeout=600))
    result.check({"A": ["loadscreen pick entry=0"]}, match={"A1": [r"save done slot=\d+ ok=true"]},
                 also=result.reload_problems("A"))


TAGGED = re.compile(r"load screen: tagged (save_[^:\r\n]+): [^\r\n]*\| CO-OP . with ([^\r\n]+?) . Geoscape \|")
PICKED = re.compile(r"loadscreen pick entry=\d+ id=\d+ file=([^\r\n]+)")
GUEST_NAME = re.compile(r"CoopRoster: name of player 1: ([^\r\n]+)")
SAVED = re.compile(r"save done slot=\d+ ok=true file=([^\r\n]+)")


def test_coopsave_tag(play):
    # The Load screen tags only the saves the game wrote while co-op was on. The host saves its new campaign (1, no
    # co-op), hosts from the pause menu's Co-op item (a dialog shows the address guests join at, @shot, and the host
    # closes it), B joins,
    # and the host saves (2). It loads save 1 again (no co-op) and saves (3), loads save 2 (co-op; its server stays
    # open through the loads) and saves (4), then quits. Started again, the host opens the Load screen from the main
    # menu: saves 2 and 4 carry the tag with B's player name, 1 and 3 none (@shot). The host clicks save 4 there (the
    # four saves share a minute, and the screen lists same-minute saves in any order) and hosts again on the port set
    # by @port; B rejoins.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
        + ["1|@save", "1|@port {port}"] + HOST_FROM_PAUSE + ["3|@shot",
              "1|@closescreen CoopHostScreen", "1|@waitconn", "1|@waitloaded 1", "1|@save", "1|@loadsaved 1",
              "1|@waitstrategy", "1|@save", "1|@loadsaved 2", "1|@waitstrategy", "1|@waitguests 1", "1|@save",
              "1|@quit"],
        "B": GUEST + ["1|@waitfp 900", "1|@histinfo"],
    }, restart={
        # the Load screen lists the saves and their tags some seconds after it opens; no step waits for its list
        "A": ["1|@port {port}", "2|@loadscreen", "5|@shot", "1|@loadscreenpick {saved}", "1|@waitstrategy",
              "1|@histinfo", "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    saves = [f.strip() for f in SAVED.findall(result.logs.get("A1", ""))]
    picked = [f.strip() for f in PICKED.findall(result.logs.get("A", ""))]
    tagged = {f.strip(): name.strip() for f, name in TAGGED.findall(result.logs.get("A", ""))}
    guest = [name.strip() for name in GUEST_NAME.findall(result.logs.get("A1", ""))[:1]]
    want = {saves[1]: guest[0], saves[3]: guest[0]} if len(saves) == 4 and guest else None
    got = {f: tagged.get(f) for f in saves}
    recorded = re.findall(r"save tags: wrote (.+?) (in co-op|without co-op)", result.logs.get("A1", ""))
    want_recorded = [(f, mode) for f, mode in zip(saves, ["without co-op", "in co-op", "without co-op", "in co-op"])]
    result.check({
        "A1": ["host dialog: address", "closescreen CoopHostScreen", "partner joined: player slot 1"],
        "A": ["host: co-op campaign loaded on the Avenger: hosting again", "partner joined: player slot 1"],
        "B": ["guest: lost the host", "guest: reconnected, given player 1", "entering the Avenger with the host's campaign"],
    }, also=result.reload_problems("A")
        + ([] if want and got == {**{f: None for f in saves}, **want} and picked[:1] == [saves[3]]
           else [f"A: saves {saves}: tags {got}, wanted B's name {guest} on the 2nd and 4th only; loaded {picked[:1]}"])
        + ([] if [(f.strip(), mode) for f, mode in recorded] == want_recorded
           else [f"A1: save records {recorded}, wanted {want_recorded}"]))


# @dialogokover's line: the Load screen's selection before the click and once the row under the cursor had the mouse
CURSOR_ROW = re.compile(r"dialogokover 3 selection=\d+->(\d+) file=(.+?) focused=")
SAVE_FRAMES = re.compile(r"CoopHarness: save slot=(\d+) frames=(\d+) fp=")
SAVE_FILE = re.compile(r"CoopHarness: save done slot=(\d+) ok=true file=([^\r\n]+)")
HOST_READY = re.compile(r"CoopHarness: ready tag=A .*? historyFrames=(\d+)")


def picked_load_problems(text: str) -> list[str]:
    """The click over row 3 (@dialogokover 3) moved the Load screen's selection to a save of other frames than the one
    @loadscreenpick picked, and the map the host loaded next has the frames the picked save's @save logged."""
    slot_frames = dict(SAVE_FRAMES.findall(text))
    frames = {file.strip(): slot_frames.get(slot) for slot, file in SAVE_FILE.findall(text)}
    picked, cursor = PICKED.search(text), CURSOR_ROW.search(text)
    if not picked or not cursor:
        return ["A: no @loadscreenpick or @dialogokover 3 line"]
    pick, row = picked.group(1).strip(), cursor.group(2).strip()
    if cursor.group(1) != "3" or frames.get(row) in (None, frames.get(pick)):
        return [f"A: after the click over row 3: {cursor.group(0)!r}; the pick {pick}, the saves' frames {frames}"]
    loaded = HOST_READY.search(text, cursor.end())
    if not loaded or loaded.group(1) != frames[pick]:
        return [f"A: the loaded map has {loaded.group(1) if loaded else 'no'} frames; the picked {pick} has"
                f" {frames[pick]}, the cursor's row's {row} {frames[row]}"]
    return []


def test_loadscreen_picked_save(play):
    # The host loads a save from its pause menu's Load screen with its guest connected: the load waits half a second
    # for the word to leave (UIScreenListener_CoopPauseMenu.QUIT_DELAY). During the wait the row under the cursor
    # takes the selection (UISaveLoadGameListItem.OnMouseEvent), and the question's Confirm button sits over the list's
    # fourth row: in the live game of 2026-12-10 ten such loads read the fourth row's older save. The host saves four
    # times with frames between the saves, picks the top row and clicks Confirm over the fourth row (@dialogokover 3):
    # the loaded map has the frames of the picked save. The guest joins once the host's Load screen is built.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER]
             + ["1|@save", "1|@burst 2"] * 3 + ["1|@save"] + HOST_LOAD
             + ["1|@loadscreenpick", "1|@dialogokover 3", "1|@waitstrategy", "1|@waitguests 1", "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange", "1|@waitstrategy", "1|@histinfo"],
    }, start_after=LOAD_JOIN, timeout=900))
    result.check({"A": HOST_LOADS}, also=picked_load_problems(result.logs.get("A", "")))


def test_menu_trips(play):
    # The pause menu's "Exit to main menu" (@mainmenu) in both roles, within one game process each. B joins, goes back
    # to the main menu and joins again. Then the host saves, goes back to the main menu and loads that save from there
    # (@loadsaved): it hosts again by itself, and B, sent to the main menu, rejoins. Last, the host exits the game.
    # Each connection gives each side a mirror event manager that shares the critical section of
    # Default__X2EventManager, and the map load after a closed connection collects its mirror: without
    # CoopMirrorKeeper the second collected mirror frees that block twice, and the heap check stops the run. With it,
    # no block is freed twice while the games run; at the host's exit the engine frees the block once per kept mirror
    # (RunResult.notes).
    result = play(Scenario({
        # @waitguests clears the leaves it saw when it starts, so the host starts its wait for 0 guests before it
        # lets B go (@signal)
        "A": HOST + ["1|@signal", "0|@waitguests 0", "1|@waitguests 1", "1|@sendfp", "1|@histinfo",
                     # B, sent to its main menu by the host's exit, gets there before the host loads and hosts again.
                     # After the load the host waits for B's third join first: until the roll call for B's closed
                     # connection ends, after the load, the host still counts B on the Avenger, and a @waitguests 1
                     # 2.5 s after the load passed on that slot before B came back (runs
                     # 20261209-201728-test_menu_trips-az6tf8x9, 20261209-225207-test_menu_trips-21kty2xy, Launch-A.log
                     # 884-890: met at 70.68, B's slot dropped at 70.98, the host hosted again at 71.76)
                     "1|@save", "1|@mainmenu", "5|@loadsaved", "1|@waitstrategy", "1|@waitjoins 3", "1|@waitguests 1",
                     "1|@sendfp", "1|@histinfo", "3|@quit"],
        # B joins again only after the host's roll call for its closed connection has ended, 5 to 7 s after the close
        # (RollCallSeconds on a clock of whole seconds, read once a second): a hello of the same game before that end
        # keeps its slot as a reconnect (CoopJoin.AnswerHello), and the host never counts B gone (runs
        # 20261205-001804-test_menu_trips-ya3pnz8c, 20261206-035253-test_menu_trips-tjvzrhul: B's hello 4.8 s after the
        # close). B's close comes 0.05 s after its main menu has loaded.
        "B": GUEST + ["1|@waitsignal 120", "2|@mainmenu", "12|@connect 127.0.0.1 {port}", "1|@waitstrategy",
                      "1|@waitfp", "1|@histinfo", "1|@waitfp 600", "1|@histinfo",
                      # the host's exit sends B to the main menu; the host has ended by then
                      "1|@waitmapchange", "5|@netinfo"],
    }, timeout=900))
    result.check({
        "A": ["mainmenu: exit to the main menu accepted", "guest slot 1 disconnected; the host controls its soldiers",
              "partner joined: player slot 1 (wanted 1)", "host: co-op campaign loaded on the Avenger: hosting again"],
        "B": ["mainmenu: exit to the main menu accepted", "the host gave us player slot 1", "guest: lost the host",
              "guest: reconnected, given player 1", "entering the Avenger with the host's campaign"],
    }, match={"A": [r"save done slot=\d+ ok=true"]})


def test_dropguest(play):
    # The runner kills the guest 8 s into its own first turn and starts it again. The guest had loaded the mission, so
    # its soldiers wait for it with no time limit: once the wait's box says the guest dropped, the host presses Take over
    # now, a toast says that the host plays the guest's soldiers (@shot), and the host plays the guest's group. The
    # restarted guest joins the running mission as a watcher, and in round 2 the host hands it its group again. Rounds:
    # host group, guest group, aliens. The host waits for the guest's mission map (its third "CoopLoaded": Avenger,
    # mission, mission again) before it ends its round-2 turn. Each machine applies the kismet state handed over with a
    # turn: the restarted guest, which never loaded the Avenger, numbers its parcel levels lower than the host does
    # (run 20261129-181608-test_dropguest).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn"] + TAKE_OVER + ["1|@waittoast play for them", "1|@shot",
           "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@waitloaded 3", "2|@endturn",
           "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        # the runner kills B at its last step's "done": 8 s into its own first turn
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "8|@groups"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@groups", "2|@endturn",
              "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["guest slot 1 disconnected; its soldiers wait for it in the mission",
              "player 1 left during its turn: the turn waits for it and starts again from the hand-over",
              "player 1 left the mission: its soldiers wait for it with no time limit, until it watches the mission"
              " again or the host presses Take over now",
              "player 1: the host pressed Take over now after",
              "player 1 is away: the host takes over initiative", "resumed unit actions at initiative",
              "is away: you play for them",
              "partner joined: player slot 1 (wanted 1)",
              "host: player 1 joined the running mission: sending the mission history"],
        "B1": ["turn banner: YOUR TURN (player 1)"],
        "B": ["slot wanted=1", "the host gave us player slot 1", "loading the host's mission as a watcher:",
              "entering the mission as a watcher", "switch turn received: taking over initiative",
              "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost=", "WARNING kismet state not applied"], "B1": ["Accessed None 'PRES'"],
               "B": ["Accessed None 'PRES'", "WARNING kismet state not applied"]},
       match={"A": [GUEST_GROUP_ACTIVE.format(0)], "B": [GUEST_GROUP_ACTIVE.format(1)]})


def _units_now(text: str) -> list[list[str]]:
    """The unit lines of each "@unitsnow" in a log, in order."""
    return [re.findall(r"unitnow (unit=.*)", block.split("unitsnow end")[0]) for block in text.split("unitsnow begin")[1:]]


def test_dropwait_rejoin(play):
    # The runner kills the guest in its own first turn, after it moved a soldier, and starts it again. While the guest
    # plays, the host sees the soldier it has selected under the turn banner (@shot), and the move stays out of the
    # feed. The guest had loaded the mission, so its soldiers wait for it with no time limit: the host keeps watching
    # that turn, says that the guest dropped (toast), shows "<name> dropped m:ss ago" with the Take over now button,
    # then "<name> is loading the mission (m:ss so far)" once the guest is back and
    # acknowledged the mission but still loads it (@shot each). No toast says that the guest is reconnecting or back
    # while that box shows. Only once the guest has loaded the mission and watches it does the host say that it is back
    # (toast) and hand it the same turn again: its units stand where they stood at the hand-over, with the same health
    # and action points (@unitsnow before the move in the first process and at the restarted turn's start), and the
    # move made before the kill is gone. The restarted guest's join screen, still up on the mission map until it shows,
    # names the mission map, not the Avenger.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitpresence on",
                                     "0.5|@shot", "1|@waitline ago. Their soldiers wait", "1|@shot",
                                     "1|@waitline is loading the mission (", "1|@shot",
                                     "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        # the move plays out and reaches the host before the runner kills B at its last step's "done"
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@unitsnow", "1|@move owner:1 4", "6|@unitsnow"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@unitsnow",
              "1|@waittoast Your turn starts again", "1|@shot", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600",
              "1|@histinfo"],
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    first, again = _units_now(result.logs.get("B1", "")), _units_now(result.logs["B"])
    also = []
    if len(first) < 2 or not first[0] or first[0] == first[1]:
        also.append(f"B1: no move between its two @unitsnow: {first}")
    if not again or not first or again[0] != first[0]:
        also.append(f"units at the restarted turn's start: {again[:1]}, expected those at the hand-over: {first[:1]}")
    # the guest's move before the kill reaches no feed
    also += [f"B1: a move in the feed: {m!r}" for m in re.findall(r"feed sent: .+ - Move\b.*", result.logs.get("B1", ""))]
    a = result.logs["A"]
    # from the drop on: the guest joined and loaded the mission once before, at its start
    order = ["player 1 left the mission", "partner joined: player slot 1",
             "guest has the mission history: telling it to load the map", "player 1 finished loading",
             "player 1 watches the mission", "player 1 is back: its turn starts again from the hand-over"]
    at = [a.find(order[0])]
    for line in order[1:]:
        at.append(a.find(line, max(at[-1], 0)))
    if -1 in at:
        also.append(f"A: the rejoin's steps not in the order {order}: {at}")
    else:
        # the line the host showed when the guest had acknowledged the mission and still loaded it
        shown = a[a.rfind("status line: ", 0, at[3]):].split("\n", 1)[0]
        if "is loading the mission (" not in shown:
            also.append(f"A: status line while the guest loads the mission: {shown!r}")
    also += wait_toast_problems("A", a)
    result.check({
        "A": ["guest slot 1 disconnected; its soldiers wait for it in the mission",
              "player 1 left during its turn: the turn waits for it and starts again from the hand-over",
              "is loading the mission (",
              "player 1 is back and has loaded the mission after",
              "player 1 is back: its turn starts again from the hand-over; switch sent again for initiative",
              "shot: drawn CoopTakeOverButton on CoopHUDScreen: Take over now"],
        "B": ["told the host: watching the mission", "switch turn received: taking over initiative",
              "toast shown: You dropped. Your turn starts again.",
              "loading screen up: step 3: Loading the mission / You join"],
    }, forbid={"A": ["alien=0 lost=", "the host takes over initiative", "Take over now pressed"],
               "B1": ["Accessed None 'PRES'"], "B": ["Accessed None 'PRES'"]},
       match={"A": [r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: .+'S TURN", r"toast shown: .+ is back",
                    r"CoopPresence: marks: .+ (?:look|move) unit \d+",
                    r"shot: drawn CoopWaitText on CoopHUDScreen: .+ dropped \d+:\d\d ago\. Their soldiers wait for them\."]},
       also=also)


def test_dropwait_takeover(play):
    # As in test_dropwait_rejoin the guest dies in its own first turn and starts again. While it is back but still
    # loads the mission ("<name> is loading the mission"), the host presses Take over now (@shot before, right after:
    # the host's YOUR TURN, and of the toast that names the guest once): the host plays the guest's group in round 1 (its
    # @groups: runBy=0), the turn does not go to the loading guest, and the guest, once it watches the mission, gets
    # its group back in round 2; the host's toast says that the guest is back, with no wait's line on screen. There the
    # guest opens the chat with its key (H) and sends a line, shown in its colour (@shot); the host hears it. The
    # restarted guest holds its ack of that hand-over 6 s (@holdack), so the host shows "Handing the turn to
    # <name>..." (@shot).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn",
                                     "1|@waitline is loading the mission (", "0.5|@shot",
                                     "0.5|@clickui CoopTakeOverButton", "0.5|@shot", "1|@waittoast play for them",
                                     "0.5|@shot",
                                     "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@waitloaded 3",
                                     "2|@endturn", "1|@waitline Handing the turn to", "0.5|@shot", "1|@waitmyturn",
                                     "2|@endturn", "1|@sendfp", "1|@histinfo"],
        # the runner kills B at its last step's "done": 8 s into its own first turn
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "8|@groups"],
    }, rejoin={
        "B": ["1|@holdack 6", "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@groups",
              "1|@presskey H", "1|@chatsend hello from player 2", "0.5|@shot",
              "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["Take over now pressed", "player 1: the host pressed Take over now after",
              "player 1 is away: the host takes over initiative", "resumed unit actions at initiative",
              "status line: Handing the turn to", "shot: drawn CoopTakeOverButton on CoopHUDScreen: Take over now",
              "shot: drawn CoopTurnBannerText on UITurnOverlay: YOUR TURN",
              "turn banner sound: SoundTacticalUI.TacticalUI_XCOMTurn",
              "chat Player 2: hello from player 2", "sound: Play_MenuOpenSmall"],
        "B": ["switch turn received: taking over initiative", "turn banner: YOUR TURN (player 1)",
              "loading the host's mission as a watcher:",
              "test: holding the partial history ack 6 s", "presskey H runs: CoopChat", "chat input opened",
              "chatsend field=tfInput.text typed=hello from player 2 press=true release=false open=false"],
    }, forbid={"A": ["alien=0 lost=", "is back: its turn starts again from the hand-over"],
               "B": ["Accessed None 'PRES'", "Your turn starts again"]},
       # the counter names nobody while the guest loads the mission: the wait box says who loads
       match={"A": [GUEST_GROUP_ACTIVE.format(0), r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: YOUR TURN /\s+/ -",
                    r"shot: drawn EventNotice on UIEventNotices: .+ is away You play for them",
                    r"toast shown: .+ is back"],
              "B": [GUEST_GROUP_ACTIVE.format(1), GUEST_WINDOW_SHOWN]},
       # the rejoined guest chats in the game's window: a second one crashes the screen
       also=wait_toast_problems("A", result.logs["A"])
       + second_window_problems("B", result.logs["B"], "loading the host's mission as a watcher:"))


def test_dropwait_toasts(play):
    # Ann hosts, Bob joins. At the mission's start the box says that Ann's game waits for Bob to load the mission, and
    # no toast says that Bob is reconnecting or back. Bob's game dies in his own first turn; started again, it stays on
    # the main menu. 2.5 s after the toast that Bob dropped, Ann presses Take over now: the toast that she plays Bob's
    # soldiers takes the drop toast's place within a second, and no toast says that Bob is reconnecting.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
            "1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitline ago. Their soldiers wait",
            # the host stays in the mission 12 s after Take over now, the time in which no reconnecting toast may show
            "2.5|@clickui CoopTakeOverButton", "12|@histinfo"],
        # the runner kills B at its last step's "done": 8 s into its own first turn
        "B": [NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitmyturn", "8|@groups"],
    }, rejoin={"B": [NAME_STEP["B"]]}, apart=("B",), timeout=1200))
    a = result.logs["A"]
    result.check({"A": ["Take over now pressed", "status line: Bob is loading the mission ("]},
                 also=wait_toast_problems("A", a) + takeover_toast_problems("A", a, "Bob"))


def test_dropwait_restart(play):
    # Ann hosts, Bob joins. Bob's game dies while he watches Ann's first turn; started again, it stays on the main menu.
    # His soldiers wait for him, and Ann picks Restart Mission. On the rebuilt mission they still wait for him: the box
    # says how long ago he dropped, counted from the drop, with its Take over now button (@shot), the pause menu's Co-op
    # screen has the Take over now row (@shot), and once Ann ends her turn Bob's group's turn waits for him (the rebuilt
    # mission's XCom group splits for Bob though he is away). There Ann presses Take over now in the box and plays Bob's
    # group.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
            "1|@waitmyturn", "1|@waitloaded 2", "1|@waitline ago. Their soldiers wait",
            # Ann restarts 5 s after the drop, so a time away counted from the restart is 5 s short of the drop's
            "5|@pausemenu", "1|@restartdialog", "1|@dialogok", "1|@waittactical", "1|@missionstart", "1|@waitmyturn",
            "1|@waitline ago. Their soldiers wait", "0.5|@shot",
            "1|@pausemenu", "1|@pausepick Co-op", "1|@shot", "1|@closescreen CoopLobbyScreen",
            "1|@closescreen UIPauseMenu", "2|@endturn", "3|@shot", "1|@clickui CoopTakeOverButton",
            "1|@waittoast play for them", "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitwatching", "3|@groups"],
    }, rejoin={"B": [NAME_STEP["B"]]}, apart=("B",), timeout=1500))
    print(f"screenshots: {result.shots}")
    a = result.logs["A"]
    restart = a.find("host: Restart Mission: the server closes while the mission is built again")
    also = [f"A: {line!r} not after the restart" for line in (
        "is still away on the new map", "shot: drawn CoopWaitText on CoopHUDScreen: Bob dropped",
        "shot: drawn CoopLobbyAction", "waits for it with no time limit, until it watches the mission",
        "split XCom group at mission start for the guests away at the map change", "Take over now pressed")
        if restart == -1 or a.find(line, restart) == -1]
    # the time away on the rebuilt mission counts from the drop, before the restart: on the log's own clock, a count
    # from the drop's line. A fixed floor of 10 s failed once the rebuild took 7.5 s (run
    # 20261210-055204-test_dropwait_restart-thjxb8yh: dropped 9 s before, said 0:09)
    away = re.search(r"player 1 dropped (\d+):(\d\d) ago and is still away on the new map", a)
    dropped = line_times(a, "player 1 left the mission")
    if away and dropped:
        since_drop = line_times(a, away[0])[0] - dropped[0]
        if int(away[1]) * 60 + int(away[2]) < since_drop - 2:
            also.append(f"A: time away on the rebuilt mission {away[1]}:{away[2]}, expected the time since the drop"
                        f" ({since_drop:.0f} s)")
    result.check({
        "A": ["player 1 left the mission: its soldiers wait for it with no time limit, until it watches the mission"
              " again or the host presses Take over now",
              "waits kept for the new map of this mission (a mission's build): player 1 drop wait away",
              "ago and is still away on the new map: its soldiers wait for it until it watches the mission again or"
              " the host presses Take over now",
              "host: mission built, server reopened; waiting for guests",
              "waits for it with no time limit, until it watches the mission or the host presses Take over now or Start"
              " without them",
              "player 1: the host pressed Take over now after", "the host plays the turn of player 1",
              "shot: drawn CoopTakeOverButton on CoopHUDScreen: Take over now"],
        "B1": ["told the host: watching the mission"],
    }, forbid={"A": ["alien=0 lost=", "waits reset (a mission's build): dropped",
                     "waits reset (a game was loaded): dropped"]},
       match={"A": [GUEST_GROUP_ACTIVE.format(0),
                    r"shot: drawn CoopWaitText on CoopHUDScreen: Bob dropped \d+:\d\d ago\. Their soldiers wait for them\.",
                    r"shot: drawn CoopLobbyAction\d+ on CoopLobbyScreen: TAKE OVER NOW"]},
       also=also + wait_toast_problems("A", a) + takeover_toast_problems("A", a, "Bob"))


def test_evac_rejoin(play):
    # A guest joins a mission whose evac zone is already placed. In its first turn the host calls an evac zone a few
    # tiles from its first soldier; the guest, watching, is shown it with the host's frames. The runner kills the guest
    # in its own first turn and starts it again, as in test_dropguest (the host presses Take over now and plays its
    # group): the restarted guest joins the running mission with the zone already in the history (a guest present
    # at mission start does the same with a zone the mission's kismet places before the first turn, as the Chosen
    # ambush does). In round 2 the guest has its group back: it is shown the zone, walks a soldier into it and evacuates
    # it through the HUD's call. At the host's next turn one soldier of the guest's is left in play. @shot keeps each
    # guest process's view of the zone in the run folder. At the restarted guest's second turn, its visibility manager
    # holds no frame from before the history it received last (@vischeck).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        # the zone's frames play on the watching guest before the hand-over; no step on the host sees that
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@placeevac owner:0 4", "8|@endturn"] + TAKE_OVER
        + ["1|@waitmyturn", "2|@endturn",
           "1|@waitmyturn", "1|@waitloaded 3", "2|@endturn", "1|@waitmyturn", "1|@owned 1", "2|@endturn", "1|@sendfp",
           "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@evacvis", "1|@lookevac", "3|@shot", "4|@groups"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@evacvis", "1|@lookevac",
              # the soldier's walk into the zone ends before the second @evac, and the evacuation plays before the end
              # of the turn; no step waits for either
              "3|@shot", "1|@evac owner:1", "10|@evac owner:1", "6|@endturn", "1|@waitmyturn", "1|@vischeck",
              "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["owned 1 xcom=1 alien=0"],
        "B1": ["evacvis zones=1 shown=1"],
        "B": ["loading the host's mission as a watcher:", "evacvis zones=1 shown=1"],
    }, forbid={"A": ["alien=0 lost="], "B1": ["Accessed None 'PRES'"], "B": ["Accessed None 'PRES'"]},
       match={"A": [r"placeevac unit=\d+ owner=0 at=\S+ submitted=true"],
              "B": [r"evac use unit=\d+ owner=1 submitted=true"]},
       also=vis_problems("B", result.logs.get("B", "")))


# a copy's "@deadpose" summary (CoopTacticalSteps.LogDeadPose): units down (dead, bleeding out) and what they show, and
# units removed from play and how many of them are hidden
DEADPOSE = re.compile(r"deadpose summary down=(\d+) lying=(\d+) standing=(\d+) carried=(\d+) novisual=(\d+) "
                      r"removed=(\d+) hidden=(\d+)")


def deadpose_problems(key: str, text: str, down: int, removed: int) -> list[str]:
    """Each "@deadpose" of a copy counts at least `down` units down and at least `removed` units removed from play;
    no unit down stands or lacks a visualizer, and every removed unit is hidden."""
    names = ("down", "lying", "standing", "carried", "novisual", "removed", "hidden")
    found = [dict(zip(names, map(int, m))) for m in DEADPOSE.findall(text)]
    if not found:
        return [f"{key}: no @deadpose summary"]
    problems = []
    for n, c in enumerate(found, 1):
        if c["down"] < down or c["standing"] or c["novisual"]:
            problems.append(f"{key}: @deadpose {n}: {c['down']} units down (at least {down} expected), "
                            f"{c['standing']} standing, {c['novisual']} with no visualizer")
        if c["removed"] < removed or c["hidden"] < c["removed"]:
            problems.append(f"{key}: @deadpose {n}: {c['removed']} units removed from play (at least {removed} "
                            f"expected), {c['hidden']} of them hidden")
    return problems


def test_deadbodies_rejoin(play):
    # Units dead before a guest loads the running mission lie on its screen, as on the host's. A sync to the newest
    # frame after the load (PerformingReplay) leaves them standing: the pawns take the death pose a load gives them
    # only while the load runs (XComUnitPawn.GameStateResetVisualizer reads bProcessingLoad), so the load syncs them
    # (CoopTacticalRuleset LoadTacticalGame.SyncVisualizationMgr; seen on a join to a loaded Gatecrasher save).
    # The aliens skip their turns (SkipAI). In round 1 the host calls an evac zone and one of its soldiers walks in and
    # leaves (removed from play), then it kills an alien of the mission's start, an ADVENT trooper it drops (a unit made
    # mid-mission, which the guest's start-state visuals never had) and one of the guest's soldiers. The guest watches
    # that turn: at its own turn (process B1) it shows the deaths it watched. The runner kills it then and starts it
    # again, as in test_evac_rejoin; the host presses Take over now and plays its group. The restarted guest (B) joins
    # the running mission with those units dead in the history it loads.
    # Checks (@deadpose on each copy: down = dead or bleeding out, removed = removed from play): 1. the host and B1
    # (deaths seen as they happened) show every unit down lying and every removed unit hidden, each at its next turn,
    # when its visualizer has played them (the host's three deaths play one after another: 6 s after the last kill two
    # of them had not begun, run 20261206-004928-test_deadbodies_rejoin-47n6kdea); 2. B, once it watches and again in
    # its own turn, shows the same; its load logs the units it laid down; 3. B and B1 keep the loading movie up through
    # that sync, so the load finds it and keeps the map black 4 s ("Detected loading movie"), under the game's load
    # animation (B1's launch) or the loading screen (B's join), which is up before the load stops the movie, and no unit
    # down still stands when the map shows (in run
    # 20261206-004841-test_deadbodies_rejoin-8ejr03mn the start state's visuals stopped the movie before the sync ended:
    # the map showed at once and the dead fell on camera).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        # the soldier's walk into the zone ends before the second @evac; no step waits for the walk
        + ["1|@waitmyturn", "1|SkipAI", "1|@waitloaded 2", "1|@placeevac owner:0 3", "5|@evac owner:0",
           # the walk into the zone ends before this @evac
           "10|@evac owner:0", "3|@kill alien", "1|@dropunit AdvTrooperM1 alien 6", "2|@kill newest:AdvTrooperM1",
           # the three deaths play one after another and take over 6 s before the end of the turn (run
           # 20261206-004928-test_deadbodies_rejoin-47n6kdea)
           "1|@kill owner:1", "6|@endturn"] + TAKE_OVER
        + ["1|@waitmyturn", "1|@deadpose", "2|@endturn", "1|@waitmyturn",
           "1|@waitloaded 3", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "3|@deadpose"],
    }, rejoin={
        # B's visualizer plays the loaded deaths some seconds after it starts watching; @deadpose reads the poses then
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitwatching", "5|@deadpose", "1|@waitmyturn",
              "1|@deadpose", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    loaded = ["joining: the loading movie stays up until the load's end", "Tactical Load Debug: Detected loading movie",
              "joining: the mission map shows; units down still standing: none"]
    result.check({
        "B1": ["joining: visualizers synced during the load to frame", ANIMATION_UP] + loaded,
        "B": ["loading the host's mission as a watcher:", "joining: visualizers synced during the load to frame",
              "mission loading: the loading screen is up under the loading movie"] + loaded,
    }, forbid={"B1": ["Accessed None 'PRES'", ANIMATION_DOWN],
               "B": ["Accessed None 'PRES'", "mission loading: the loading screen is not up after"]},
       match={"A": [r"evac use unit=\d+ owner=0 submitted=true", r"kill unit=\d+ owner=1 dead=true"]},
       also=deadpose_problems("A", result.logs.get("A", ""), 3, 1)
       + deadpose_problems("B1", result.logs.get("B1", ""), 3, 1)
       + deadpose_problems("B", result.logs.get("B", ""), 3, 1))


def test_towercopies_solo(play):
    # Single player: a save inside the Wash mission, loaded again in the same process. The load's tower copies all
    # name the states of the towers as the mission built them.
    result = play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "1|@squad 4"] + WASH
                                 + LAUNCH + ["1|@waitmyturn", "1|@towers", "1|@save", "1|@loadsaved", "2|@waittactical",
                                             "1|@waitmyturn", "1|@towers", "1|@histinfo"]}, timeout=900))
    lines = towers(result.logs["A"])
    result.check({"A": ["load read ok=true"]}, also=tower_problems("A", lines, lines))
    skip_without_copies(lines, lines)


def test_towercopies(play):
    # test_dropguest on the Wash plot: the runner kills the guest 6 s into its first turn, the host presses Take over
    # now and plays the guest's group, and the restarted guest joins the running mission and
    # gets its group back in round 2: it moves a soldier and ends its turn, and the fingerprint barrier follows at its
    # next turn. On each of the guest's loads of the mission map, each tower copy names a tower state of the host's,
    # and the guest holds no state of its own on the towers' tiles; the host ends with the tower states it built. At
    # the restarted guest's second turn, its visibility manager holds no frame from before the history it received
    # last (@vischeck).
    result = play(Scenario({
        "A": HOST + ["1|@squad 4", "1|@tagsquad"] + WASH + LAUNCH
        + ["1|@waitmyturn", "1|@towers", "1|@waitloaded 2", "2|@endturn"] + TAKE_OVER
        + ["1|@waitmyturn", "1|@groups", "2|@endturn",
           "1|@waitmyturn", "1|@waitloaded 3", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo",
           "1|@towers"],
        # the runner kills B at its last step's "done": 5 s into its own first turn
        "B": GUEST + ["1|@waittactical", "1|@towers", "1|@waitmyturn", "1|@towers", "5|@groups"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@towers", "1|@waitmyturn", "1|@groups",
              "1|@move owner:1 4", "3|@towers", "2|@endturn", "1|@waitmyturn", "1|@vischeck", "1|@waitfp 600",
              "1|@histinfo", "1|@towers"],
    }, timeout=1500))
    host = towers(result.logs.get("A", ""))
    also = [] if host and host[-1]["states"] == host[0]["states"] else [f"A: tower states {host}, not as built"]
    result.check({
        "A": ["player 1 is away: the host takes over initiative",
              "host: player 1 joined the running mission: sending the mission history"],
        "B1": ["turn banner: YOUR TURN (player 1)"],
        "B": ["loading the host's mission as a watcher:", "switch turn received: taking over initiative",
              "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost="], "B1": ["Accessed None 'PRES'"], "B": ["Accessed None 'PRES'"]},
       match={"B": [r"move unit=\d+ owner=1"]},
       also=also + tower_problems("B1", towers(result.logs.get("B1", "")), host)
       + tower_problems("B", towers(result.logs.get("B", "")), host)
       + vis_problems("B", result.logs.get("B", "")))
    skip_without_copies(towers(result.logs.get("B", "")), host)


def test_guestdies_return(play):
    # The host wins the mission and goes back to the Avenger: it closes the connection for the return, and reopens it
    # on the Avenger. The runner kills the guest right after that close (the guest's second closed connection; the
    # first one is the host's close for the mission build), before the guest reconnects, and starts it again. The
    # restarted game joins from the main menu and asks for its old slot (CoopGuestMemory); the host, waiting on the
    # Avenger for the mission's guests, takes it as the mission's guest back and sends it the campaign at once
    # (CoopLink.HostGuestJoined), without waiting out WaitForGuestsSeconds. Both end on the same campaign.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission",
                                     "1|@waitloaded 3", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitclosed 2"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200))
    first = result.logs.get("B1", "")
    closed = first.find("the host is going back to the Avenger")
    also = [f"B1: {line!r} after the host closed for the return: the guest died after it reconnected"
            for line in ("guest: reconnected", "the host gave us player slot") if closed >= 0 and line in first[closed:]]
    result.check({
        "A": ["host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "host: back on the Avenger: server reopened; waiting for guests [1]",
              "host: guests back [1] of [1] : sending the campaign",
              "guests have the campaign: telling them to enter the Avenger"],
        "B1": ["the host is going back to the Avenger; the connection closes until it is there"],
        "B": ["slot wanted=1", "the host gave us player slot 1", "entering Avenger as mirror"],
    }, forbid={"A": ["host: stopped waiting for guests on the Avenger"], "B1": ["Accessed None 'PRES'"],
               "B": ["Accessed None 'PRES'"]}, also=also)


@pytest.mark.parametrize("dies", ["load", "wait"])
def test_guestdies_launch(play, dies):
    # The guest's game dies during the mission's start, and the player starts it again. load: the guest is back after
    # the launch's close and has the mission; the runner kills it while its mission map loads (its steps end on that
    # map's first frame), and the host sees it leave: its toast says that the guest dropped. wait: the runner kills the
    # guest on the main menu, where it waits for the host to reopen after the launch's close. The guest never loaded the
    # mission, so its soldiers have the launch wait, with no time limit, and the line "<name> is loading the mission
    # (m:ss so far). Their soldiers wait for them." load: the guest stays in that wait after it left; the host's first
    # turn begins once it sees the guest's connection closed, the host's group ends its turn, the guest's group turn
    # waits for the guest (@shot), and the host presses Start without them. wait: the host's first turn waits for the
    # guest, not back since the build (CoopTacticalRuleset.TurnPhase_CoopStartHold), with the wait's box and its Start
    # without them button (@shot); the host presses the button, and the turn begins (@shot of the toast and YOUR TURN).
    # Then the host plays the guest's group in round 1 by itself, with no Take over. wait: the host conceals its squad
    # at its round-2 YOUR TURN, which shows under the SQUAD CONCEALED label (@shot). The restarted guest starts once
    # the host plays the guest's group (load: its @groups step there, 2 s before it ends that turn; a guest takes
    # longer to start and join) or once the host has stopped waiting (wait). It joins the
    # running mission as a watcher and gets its group in round 2: the host waits for its join and its mission map before
    # it ends its round-2 turn. Once the guest watches the mission, the host's toast says that it is back, with no wait's
    # line on screen.
    load = dies == "load"
    rounds = (["1|@waitmyturn", "1|@waitclosed 2", "4|@endturn", "1|@waitline is loading the mission (", "1|@shot",
               "1|@clickui CoopStartWithoutButton", "1|@waittoast play for them",
               "1|@waitmyturn", "1|@groups", "2|@endturn"] if load
              else ["1|@waitline is loading the mission (", "0.5|@shot",
                    "1|@clickui CoopStartWithoutButton", "1|@waittoast play for them", "0.5|@shot", "1|@waitmyturn",
                    "2|@endturn",
                    "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitbanner YOUR TURN", "0.1|@conceal", "1|@shot"])
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + rounds
        + ["1|@waitmyturn", f"1|@waitjoins {3 if load else 2}", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn",
           "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST + ["1|@waitmapchange"] * (2 if load else 1),
    }, rejoin={
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn", "1|@groups", "2|@endturn",
              "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"B": ("A", "units xcom=" if load else "host: stopped waiting for guests after")},
        timeout=1500))
    print(f"screenshots: {result.shots}")
    # the kill point: load, before the guest's mission map finished loading; wait, before the guest was back
    start, late = (("loading the host's mission as a watcher", "told the host: map loaded") if load
                   else ("guest: lost the host", "guest: reconnected"))
    first = result.logs.get("B1", "")
    at = first.find(start)
    also = [f"B1: {late!r} after {start!r}: the runner killed the guest too late"] if at >= 0 and late in first[at:] else []
    result.check({
        "A": ["partner joined: player slot 1 (wanted 1)",
              "host: player 1 joined the running mission: sending the mission history",
              "status line: Bob is loading the mission ("]
        # load: the guest's group turn waits for the guest until the host presses Start without them; wait: the host
        # pressed Start without them before that turn came, so it never waits
        + (["host: guests back [1] of [1] : sending the mission",
            "guest slot 1 disconnected; its soldiers wait for it in the mission",
            "player 1 left before it loaded the mission: its soldiers still wait for it, away",
            "waits for it with no time limit, until it watches the mission or the host presses Take over now or Start"
            " without them",
            "Start without them pressed", "player 1: the host pressed Start without them after",
            "the host plays the turn of player 1"]
           if load else ["host: mission built, server reopened; waiting for guests [1]",
                         "Start without them pressed", "player 1: the host pressed Start without them after",
                         "conceal: squad concealed before=",
                         "turn banner sound: SoundTacticalUI.TacticalUI_XCOMTurn",
                         "shot: drawn CoopTurnBannerText on UITurnOverlay: YOUR TURN",
                         "shot: drawn CoopStartWithoutButton on CoopHUDScreen: Start without Bob"]),
        "B1": ["loading the host's mission as a watcher:"] if load
        else ["guest: lost the host (a mission is built without connection, or it left)"],
        "B": ["slot wanted=1", "the host gave us player slot 1", "loading the host's mission as a watcher:",
              "entering the mission as a watcher", "switch turn received: taking over initiative",
              "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost=", "WARNING kismet state not applied", "Take over now pressed",
                     "host: stopped waiting for guests after" if load else "host: guests back [1] of [1] : sending the mission"],
               "B1": ["Accessed None 'PRES'"], "B": ["Accessed None 'PRES'", "WARNING kismet state not applied"]},
       match={"A": [GUEST_GROUP_ACTIVE.format(0), r"toast shown: .+ is back"]
              + ([] if load
                 else [r"host: stopped waiting for guests after \d+ s: the host pressed Start without them",
                       r"shot: drawn CoopWaitText on CoopHUDScreen: .+ is loading the mission \(\d+:\d\d so far\)\. "
                       r"Their soldiers wait for them\.",
                       r"shot: drawn EventNotice on UIEventNotices: .+ is away You play for them"]),
              "B": [GUEST_GROUP_ACTIVE.format(1)]}, also=also + wait_toast_problems("A", result.logs["A"]))


def test_missionjoin_return(play):
    # The guest's game dies on the main menu while the host builds a mission, and starts again once the host has
    # started without it: the restarted game joins the running mission as a watcher, its first campaign in that
    # process. The host wins and goes back to the Avenger. At the host's close for the return the guest keeps no
    # control, and back on the Avenger with the host's campaign it sends no batch: the host merges nothing from it.
    # The guest of runs 20261201-181853-test_guide_campaign-xglb_tvi and 20261202-041851-test_guide_campaign-ufxe3yal
    # took control at that close, and its batch put the finished mission back into the host's XComHQ.
    # The host's Avenger HUD comes 25 s late (@holdhud), as on a slow PC: the server the return reopens on a timer and
    # its guest are back before it. The HUD finds a server opened on this map, which no save brought: it stays open,
    # and the guest hears of no load. Break: CoopLink.HostLoadedGame reads it as a save loaded with the server open
    # (run 20261207-193255-test_missionjoin_return-pw4843pt: the guest got the campaign, then "is loading a save", and
    # rejoined).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + ["1|@waitline is loading the mission (", "1|@clickui CoopStartWithoutButton", "1|@waittoast play for them",
           "1|@waitmyturn", "2|@endturn",
           "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitjoins 2", "1|@waitloaded 2", "1|@markloaded",
           # the host's held HUD (@holdhud 25) comes up before its fingerprint goes; no step waits for the HUD
           "1|@holdhud 25", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss", "20|@sendfp",
           "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"B": ("A", "the host pressed Start without them after")}, timeout=1500))
    result.check({
        "A": ["host: player 1 joined the running mission: sending the mission history",
              "host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "holdhud: the world paused for 25 s before the Avenger's HUD",
              "host: kept the server: first Avenger HUD after hosting on this map (the return's reopen, Host co-op),"
              " no save loaded with it open; guests connected: [1]"],
        "B": ["loading the host's mission as a watcher:",
              "connection closed: the host left; this copy of the campaign is no longer shared",
              "entering Avenger as mirror"],
    }, forbid={"A": ["received merge state", "host: closes the server: a save loaded on"],
               "B": ["baton=mine", "sent batch of", "Accessed None 'PRES'",
                     "the host loads a save: its connection closes next"]})


def test_guestrestart(play):
    # Three players. Each guest remembers its slot with this host (@remember writes XComCoopGuest.ini the way a
    # join does, so the first slots do not depend on which guest connects first). The host gives soldier 0 to
    # player 1 and soldier 1 to player 2. Both guests quit on the Avenger. Player 2 (C) starts again first, once
    # the host has seen player 1 leave, so slot 1 is free when C asks: it must still get slot 2. Player 1 (B)
    # starts again once C has its slot. The host's fingerprint barrier waits until both are on the Avenger.
    def first(slot: int) -> list[str]:
        return [f"1|@remember 127.0.0.1 {{port}} {slot}"] + again() + ["1|@quit"]

    def again() -> list[str]:
        return ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitfp", "1|@ownerof 0", "1|@ownerof 1",
                "1|@histinfo"]

    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              "1|@give 0 1", "1|@give 1 2", "1|@sendfp", "1|@histinfo", "1|@waitguests 0", "1|@waitguests 2",
              "1|@sendfp", "1|@histinfo"],
        "B": first(1),
        "C": first(2),
    }, restart={"B": again(), "C": again()},
       start_after={"C": ("A", "guest slot 1 disconnected"), "B": ("C", "the host gave us player slot")},
       timeout=900))
    a = result.logs["A"]
    left = a.rfind("disconnected; the host controls its soldiers")
    rejoined = re.findall(r"partner joined: player slot (\d) \(wanted (\d)\)", a[left:]) if left >= 0 else []
    owners = [r"ownerof 0 id=\d+ owner=1", r"ownerof 1 id=\d+ owner=2"]
    result.check({
        "A": ["players 3", "guest slot 1 disconnected; the host controls its soldiers",
              "guest slot 2 disconnected; the host controls its soldiers"],
        "B1": ["the host gave us player slot 1"],
        "C1": ["the host gave us player slot 2"],
        "B": ["slot wanted=1", "the host gave us player slot 1"],
        "C": ["slot wanted=2", "the host gave us player slot 2"],
    }, match={key: owners for key in ("B1", "C1", "B", "C")},
       also=[] if rejoined == [("2", "2"), ("1", "1")] else [f"A: joins after both left: {rejoined}, not player 2 then 1"])


def test_guestrestart_displaced(play):
    # Two players. A game that holds slot 1 and answers the host's roll call is a live game, so a guest that claims slot
    # 1 meanwhile is another player (a crashed or hung game answers no roll call: test_guestrestart_silentholder). B
    # plays player 1; C asks for slot 1 (@remember), which B holds. B answers the roll call, so C gets slot 2 and counts
    # as a new player: the campaign has three players. B leaves; C goes to the main menu and joins again, asks for slot
    # 2 and gets it, though slot 1 is free, and keeps it for a mission (the host wins it on its first turn) and the
    # return to the Avenger.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "1|@waitguests 1", "1|@waitloaded 2",
              "1|@waitguests 0", "1|@waitguests 1"] + SQUAD
             + ["2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@markloaded", "1|@missionstart",
                "1|@waitmyturn", "1|@waitloadedsince 1", "1|@markloaded", "2|EndBattle true", "1|@waitpostmission",
                "1|@waitloadedsince 1", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittoast joined the campaign", "1|@quit"],
        "C": ["1|@remember 127.0.0.1 {port} 1", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
              # the host notices C's leave by its roll call 5-7 s after the close; C joins again after that
              "1|@waittoast left the campaign", "1|@mainmenu", "10|@connect 127.0.0.1 {port}", "1|@waitstrategy",
              "1|@waittactical", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"C": ("B", "the host gave us player slot 1")}, apart=("B",), timeout=1200))
    c = result.logs["C"]
    given = re.findall(r"the host gave us player slot (\d)", c)
    back = c.count("guest: reconnected, given player 2")
    result.check({
        "A": ["partner joined: player slot 2 (wanted 1)", "players 3 (player 2 joined)"],
        "C": ["slot wanted=2"],
    }, forbid={"A": ["players 4"]},
       also=([] if len(given) >= 4 and set(given) == {"2"} else
             [f"C: slots from the host {given}, not only 2 (the first join, the join again, the mission build and the "
              "return)"])
       + ([] if back == 2 else [f"C: \"guest: reconnected, given player 2\" {back} times, not 2 (the mission build and "
                                "the return)"]))


def test_guestrestart_silentholder(play):
    # Two players. Player 1's game hangs, the player starts the game again and it joins while the host still lists the
    # old game's connection. B plays the old game: a hung game runs no script, so B answers no roll call and makes no
    # connection attempt (@ignorerollcalls), also when the host closes its server for the mission, and quits 45 s
    # later. C plays the game started again and asks for slot 1 (@remember). The host's roll call finds no
    # answer for slot 1, so the host closes B's connection (found by the join nonce B sent with its hello) and C gets
    # slot 1 at its first join, with the soldier of player 1, and keeps it for a mission (the host wins it on its first
    # turn) and the return to the Avenger. The campaign keeps two players. That soldier is soldier 2: @tagsquad gives
    # the first half of the squad to the host and the second half, soldier 2 among them, to player 1.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "1|@waitguests 1", "1|@give 2 1",
              "1|@waitloaded 2", "1|@waitguests 1"] + SQUAD
             + ["2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@markloaded", "1|@missionstart",
                "1|@waitmyturn", "1|@waitloadedsince 1", "1|@markloaded", "2|EndBattle true", "1|@waitpostmission",
                "1|@waitloadedsince 1", "2|@dismiss", "1|@sendfp", "1|@histinfo"],
        # the hung game keeps its connection 45 s, through the host's roll call and mission start, then quits
        "B": GUEST + ["1|@ignorerollcalls", "45|@quit"],
        "C": ["1|@remember 127.0.0.1 {port} 1", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@ownerof 2",
              "1|@waittactical", "1|@waitstrategy", "1|@waitfp 600", "1|@ownerof 2", "1|@histinfo"],
    }, start_after={"C": ("B", "the host gave us player slot 1")}, apart=("B",), timeout=1200))
    c = result.logs["C"]
    given = re.findall(r"the host gave us player slot (\d)", c)
    back = c.count("guest: reconnected, given player 1")
    gave = re.findall(r"soldier (\d+) -> player 1", result.logs["A"])
    # C's soldier 2 on its first Avenger load and after the return, by unit ID
    owners = re.findall(r"ownerof 2 id=(\d+) owner=(-?\d+)", c)
    result.check({"A": ["did not answer the roll call: closing its connection"],
                  "B": ["ignored (@ignorerollcalls)"]}, forbid={"A": ["players 3"]},
                 also=([] if len(given) >= 3 and set(given) == {"1"} else
                       [f"C: slots from the host {given}, not only 1 (the first join, the mission build and the "
                        "return)"])
                 + ([] if back == 2 else [f"C: \"guest: reconnected, given player 1\" {back} times, not 2 (the "
                                          "mission build and the return)"])
                 + ([] if len(gave) == 1 and owners == [(gave[0], "1")] * 2 else
                    [f"C: (unit, owner) of soldier 2 {owners}, not unit {gave} of player 1 on the first Avenger load "
                     "and after the return"]))


def _last_ustate(text: str) -> list[str]:
    """The unit lines of the last "@ustate * any" in a log: every unit as of the last ability frame."""
    start = max(text.rfind("ustate-frame * any"), text.rfind("ustate * any none"))
    return re.findall(r"ustate \* any (unit=.*)", text[start:]) if start >= 0 else []


@pytest.mark.parametrize("where", ["hostturn", "guestturn", "ironman", "stopwaiting"])
def test_midsave(play, where):
    # The host saves inside a mission and quits; the runner starts it again, it loads that save and hosts again by
    # itself (CoopLink.HostLoadedGame); the guest, sent to the main menu, rejoins the running
    # mission as a watcher and both play on. hostturn: a save in the host's second turn. guestturn: a save while the
    # host watches the guest's first turn (the guest's move in that turn is not in the host's history, so after the
    # reload the guest plays that turn again). ironman: no save of its own; Ironman writes its autosave as the XCom
    # turn begins, and the host loads the newest mission save. stopwaiting: as hostturn, but the guest clicks Stop
    # waiting on its "the host left" screen: the screen closes, and the guest makes no connection attempt until it
    # joins again itself (@connect). The guest moves a soldier in its first turn, so the units' last ability frame
    # differs between the two variants. After the reload the host's units as of its last ability frame (@ustate,
    # before it hands over in its second turn) equal the guest's (in its second turn, once it has the host's frames).
    # The host's fingerprint right after the load (@histinfo before it plays) is the saved one: the turns after it can
    # change a soldier (run 20261206-232933-test_midsave[hostturn]: an alien shot in the alien turn changed the
    # soldiers' part).
    ironman = where == "ironman"
    before = {"hostturn": ["2|@endturn", "1|@waitmyturn", "2|@save", "1|@quit"],
              # the host saves while it watches the guest's first turn, after the guest's move, which no host step sees
              "guestturn": ["2|@endturn", "10|@save", "1|@quit"],
              "ironman": ["2|@endturn", "1|@waitmyturn", "5|@quit"],   # Ironman's turn-start autosave is written first
              "stopwaiting": ["2|@endturn", "1|@waitmyturn", "2|@save", "1|@quit"]}[where]
    host = HOST[:2] + ["1|@ironman"] + HOST[2:] if ironman else HOST
    guest_first = ["1|@waittactical", "1|@waitmyturn", "1|@move owner:1 4"] + ([] if where == "guestturn" else ["3|@endturn"])
    guest_replay = ["1|@waitmyturn", "2|@endturn"] if where == "guestturn" else []
    # the host's game takes minutes to start again and load its save: the new join keeps trying meanwhile
    stop = (["1|@clickui CoopLoadingStop", "3|@shot", "1|@joinretryseconds 900", "1|@connect 127.0.0.1 {port}"]
            if where == "stopwaiting" else [])
    result = play(Scenario({
        "A": host + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2"] + before,
        "B": GUEST + guest_first + ["1|@waitmapchange", "1|@waitline left the campaign", "4|@shot"] + stop
             + ["1|@waittactical"] + guest_replay
             + ["1|@waitmyturn", "1|@ustate * any", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600",
                "1|@histinfo"],
    }, restart={
        "A": ["1|@port {port}", "1|@loadnewest tactical" if ironman else "2|@loadfile {saved}", "1|@waittactical",
              "1|@waitscreen CoopHostScreen 120", "1|@closescreen CoopHostScreen", "1|@histinfo",
              "1|@waitmyturn", "1|@waitloaded 1", "1|@ustate * any", "1|@groups", "2|@endturn", "1|@waitmyturn",
              "1|@groups", "2|@endturn", "1|@sendfp", "1|@histinfo"],
    }, timeout=1800))
    a, b = _last_ustate(result.logs["A"]), _last_ustate(result.logs["B"])
    also = [] if a and a == b else [f"units after the reload: A {a}, B {b}"]
    for line in ("turn banner: YOUR TURN (player 1)", "loading the host's mission as a watcher:"):
        if result.logs["B"].count(line) < 2:
            also.append(f"B: {line!r} not both before and after the rejoin")
    if where == "stopwaiting":
        also += _stopwait_problems(result.logs["B"])
    result.check({
        "A1": ["autosave requested ironman=true tactical=true client=false"] if ironman else [],
        "A": ([] if ironman else ["load read ok=true"]) + ["host: co-op campaign loaded on a mission: hosting again",
                                                          "host: hosting dialog opened in the mission",
                                                          "host: guests back [1] of", "mission history sent to guests"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)",
              " left the campaign; You rejoin when", "wait Line met"]
             + (["loading screen: Stop waiting pressed",
                 "guest: stopped (the player stopped waiting for the host): no more connection attempts"]
                if where == "stopwaiting" else []),
    }, forbid={"A": ["alien=0 lost="], "B": ["Accessed None 'PRES'"]},
       match={"A1": [] if ironman else [r"save done slot=\d+ ok=true"]},
       also=also + ([] if ironman else result.reload_problems("A")))


def _stopwait_problems(log: str) -> list[str]:
    """test_midsave[stopwaiting]: a shot shows the Stop waiting button, the shot after the click shows no loading
    screen, and the guest makes no connection attempt from the click until its own @connect."""
    problems = []
    if not any("shot: drawn CoopLoadingStop on CoopLoadingScreen: Stop waiting" in s for s in log.split("shot taken")):
        problems.append("B: no shot shows the Stop waiting button")
    stopped = log.find("guest: stopped (the player stopped waiting for the host)")
    if stopped < 0:
        return problems
    rejoin = log.find("CoopHarness: connect host=", stopped)
    if "guest: connecting to" in log[stopped:rejoin if rejoin >= 0 else len(log)]:
        problems.append("B: a connection attempt between Stop waiting and the guest's own @connect")
    after = log[stopped:].split("shot taken")[1:2]
    if not after or "shot: shown CoopLoadingScreen" in after[0]:
        problems.append("B: the shot after Stop waiting shows the loading screen, or no shot followed")
    return problems


# "@keptcontexts": the contexts the network manager keeps, and how many hold a component a projectile touched
KEPT = re.compile(r"keptcontexts count=(\d+) hits=(\d+)")


def test_load_kept_contexts(play):
    # A load in the mission with the guest's connection open. The host's soldiers shoot (as the HUD's fire button does,
    # @shoot), the host saves and loads that save (@loadsaved: a load that leaves the connection open; the pause menu's
    # closes it first, CoopLeaving). While a connection is open the network manager keeps every context of a player's
    # input, and a shot's context holds the components its projectile's path touched: in the live game of 2026-12-06
    # one held an alien's mesh, it kept the old mission map, and the host's load stopped at "World ... not cleaned up
    # by garbage collection!" (C:\xcom-coop\live\host-20261206-loadcrash.log). A shot in the open touches nothing, so
    # after the save the host's last kept shot gets its target's mesh as a touch (@touchmesh), the live game's
    # reference. The map's unload drops what the network manager and the screen listeners keep of it
    # (CoopWorldCleanup), the load ends on the mission, and the network manager keeps nothing. The next step after
    # @loadsaved runs on the loaded map. After the load the host tells its guest, closes its server and opens it again
    # (CoopLink.HostLoadedKeptOpen): the guest leaves the mission map for the main menu ("The host is loading a save"),
    # rejoins, and gets the loaded mission, the host's fingerprint. Before HostLoadedKeptOpen the guest never got the
    # loaded mission (run 20261207-012046-test_load_kept_contexts-j8mgqwhv: @waitfp timed out). The host waits for the
    # guest's load of the mission (its third "CoopLoaded"), not for its own turn: when the first shot misses, the second
    # one is taken too, the host's group has no actions left after the load, and the turn is the guest's group's, which
    # the guest does not end (run 20261207-035335-test_load_kept_contexts-k2rz7nhj: the host's @waitmyturn timed out).
    # Break: CoopWorldCleanup.ForgetWorld leaves ContextHistory as it is: the host's game stops at the load (run
    # 20261207-005340-test_load_kept_contexts-vqhc4ev9).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@dropunit AdvTrooperM1 alien 4 seen",
                                     # the shots' projectiles and their visualization end before the save
                                     "1|@shoot owner:0", "4|@shoot owner:0", "6|@save", "1|@touchmesh",
                                     "1|@keptcontexts", "1|@loadsaved", "1|@waittactical", "1|@keptcontexts",
                                     "1|@waitloaded 3", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmapchange", "1|@waitloading is loading a save", "1|@waittactical",
                      "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1200))
    kept = [(int(count), int(hits)) for count, hits in KEPT.findall(result.logs.get("A", ""))]
    also = [] if len(kept) == 2 and kept[0][0] >= 1 and kept[0][1] >= 1 and kept[1] == (0, 0) else [
        f"A: kept contexts (count, hits) {kept}: wanted a shot's context kept before the load, and none after it"]
    result.check({
        "A": ["touchmesh: kept context", "load read ok=true"],
        "B": GUEST_SEES_LOAD,
    }, forbid={"A": ["Shortest reachability from root to World"]},
       match={"A": [r"save done slot=\d+ ok=true",
                    r"world cleanup: map \S+ unloads; dropped what outlives it so its world can be collected: [1-9]\d*"
                    r" kept contexts of the network manager, [1-9]\d* with a hit component;"]},
       also=also)


def test_end_closes_the_game(play):
    # The game writes PhotoboothData.x2 about 11 s after a new campaign starts. Run
    # 20261130-093946-test_joinrefused_dialog was done 30.85 s into copy A's log, the runner killed A as it wrote that
    # file, and the cut file made every later start of that copy hang or run out of memory. These steps are done at
    # about the same time. The game's own log ends with "Log file closed" only when the game exits by itself. break:
    # kill the games at the end (game.stop), as the runner did
    result = play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "5|@histinfo"]}, timeout=300))
    log = (result.games["A"] / "Logs" / "Launch.log").read_text(encoding="utf-8", errors="replace")
    data = (result.games["A"] / "Photobooth" / "PhotoboothData.x2").read_bytes()
    counted, named = struct.unpack_from("<I", data, 12)[0], len(set(re.findall(rb"\\Campaign_(\d+)\\", data)))
    result.check(also=[f"{tag}: killed at the end" for tag in result.killed]
                 + ([] if "Log: Log file closed" in log else ["A: the game's log does not end with its exit"])
                 + ([] if named == counted else [f"A: PhotoboothData.x2 names {named} of {counted} campaigns"]))
