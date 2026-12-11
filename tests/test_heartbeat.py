"""A game that freezes with its connection open, as a game that hangs or a PC that sleeps: the runner suspends a
copy's process through its own handle (Scenario.freezes) and resumes it after the freeze's seconds. A hosts, B joins
as guest 1.

Each game sends its partners a beat every 2 s, and a partner silent for 25 s is gone (CoopHeartbeat): the host closes a
frozen guest's connection, and its roll call starts the drop wait 5 s later; a guest whose host froze shows "Connection
lost" and that the host stopped responding, and reconnects. A game that announced a map load is waited for up to the
load's bound (300 s). A host that loads a save says so and closes its server for the load, also after a load that kept
it open; its guests show "<Host> is loading a save" and rejoin once the save has loaded. A guest's pause menu in a
mission leaves its game running, as the base game's multiplayer does: it shows the host's actions behind the menu's
Options screen, and the host's next action does not wait for it.
"""
import json
import re

import pytest

from coopkit import fixtures
from coopkit.runner import Scenario, freeze_times, wall_time
from tests.test_exit import HINT, MISSION
from tests.test_guide import LOADING, STOP, Shots
from tests.test_mission import HOST_LEFT, LAUNCH, SQUAD
from tests.test_strategy import BATON_RULES, GUEST, HOST, PER_PLAYER
from tests.test_tactical import SQUAD6

# the host's line once a guest's drop wait starts in a mission
DROP_WAIT = "guest slot 1 disconnected; its soldiers wait for it in the mission"
# a guest's line when it wakes from a block it did not announce and leaves the connection (CoopHeartbeat.CheckOwnBlock)
WOKE_DROP = "with no phase announced; the host heard nothing for"
# a beat heard after a silence of LATE_BEAT_SECONDS or more (CoopHeartbeat.Heard)
BEAT_AGAIN = re.compile(r"heartbeat: player 1 beat again after (\d+) s")
# the host's line as it stops hearing a guest's beats (@ignorebeats), and the guest's as it leaves a host that does
# not hear it (CoopHeartbeat.CheckDeaf)
UNHEARD_FROM = "heartbeat: beats of player 1 go unheard for"
DEAF_DROP = "heartbeat: the host has not heard this game for"
# a status line naming a partner whose game stopped answering (CoopHeartbeat.Line, Late)
NOT_RESPONDING = "is not responding."
# Seconds from a freeze to NOT_RESPONDING. Late counts whole seconds of the wall clock, so it calls the last beat 6 s old
# once 5 to 6 s have passed. That beat left up to 2 s before the freeze, the status line shows the change within its
# second, and a run's wall times are whole seconds (wall_time): 1 to 12 s. Run
# 20261209-054022-test_heartbeat_guest_frozen-8ymecl2r measured 3 s: the guest's last beat reached the host 1.9 s before
# the trigger line, and the line came 5.4 s after that beat.
NOT_RESPONDING_AFTER = (1, 12)
# The host's Load screen blocks its game for minutes in a lab copy with many saves, with no beat sent: the guest joins
# once the screen is built (@screens), and the host waits for it there.
HOST_LOAD = ["1|@pausemenu", "1|@pausepick Load Game", "1|@screens", "1|@waitconn", "1|@waitloaded 1"]
LOAD_JOIN = {"B": ("A", "CoopHarness: screens ")}
# the host's lines as it loads a save from its pause menu (CoopLeaving, CoopLink.HostCloseForLoad), and a guest's as it
# hears so, shows it and rejoins
HOST_LOADS = ["told the others: the host loads a save; its server closes for the load",
              "host: loading a save from the pause menu: the server closed; the guests at the load rejoin once it has"
              " loaded:"]
GUEST_SEES_LOAD = ["the host loads a save: its connection closes next; this game rejoins once the save has loaded",
                   HOST_LEFT, " is loading a save",
                   "guest: reconnected, given player "]


def delay_problems(outdir, key: str, text: str, line: str, low: float, high: float) -> list[str]:
    """The log's first line holding line came between low and high seconds after the run's freeze began."""
    frozen, _ = freeze_times(outdir)
    if frozen is None:
        return ["the runner froze no game"]
    at = wall_time(text, line)
    if at is None:
        return [f"{key}: no {line!r} to time"]
    seconds = (at - frozen).total_seconds()
    if not low <= seconds <= high:
        return [f"{key}: {line!r} {seconds:.0f} s after the freeze; expected {low:g} to {high:g} s"]
    return []


def test_heartbeat_guest_frozen(play):
    # The guest's game freezes for 40 s once it watches the host's first turn. The host's status line says that the
    # guest is not responding once its last beat is 6 s old (CoopHeartbeat.Late): NOT_RESPONDING_AFTER. The host hears
    # no beat for 25 s, closes the guest's connection, and its roll call starts the drop wait 5 s later: about 30 s after
    # the freeze, while the guest is still frozen (@shot of the host's screen). The guest wakes after 40 s and leaves at
    # once: its last beat left 40 s ago and it announced nothing, so the host has closed it (CoopHeartbeat.CheckOwnBlock).
    # It shows "Connection lost", leaves the mission map and rejoins the mission. The host says that it is back and hands
    # it its turn in the round.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitline ago. Their soldiers wait",
                                     "1|@shot",
                                     "1|@waittoast is back", "2|@endturn", "1|@waitmyturn", "2|@endturn",
                                     "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitloading connection lost", "1|@waitmyturn", "2|@endturn",
                      "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "A", "player 1 watches the mission", 40)], timeout=1500))
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["heartbeat: no word from player 1 for", DROP_WAIT, "player 1 is back and has loaded the mission after"],
        "B": ["heartbeat: this game was blocked for", WOKE_DROP, "guest: lost the host",
              HOST_LEFT, "entering the mission as a watcher", "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost="], "B": ["Accessed None 'PRES'", "heartbeat: no word from the host"]},
        also=delay_problems(result.outdir, "A", result.logs["A"], DROP_WAIT, 25, 40)
        + delay_problems(result.outdir, "A", result.logs["A"], NOT_RESPONDING, *NOT_RESPONDING_AFTER)
        + delay_problems(result.outdir, "B", result.logs["B"], HOST_LEFT, 38, 50))


def test_heartbeat_guest_frozen_rollcall(play):
    # The guest's game freezes for 28 s once it watches the host's first turn. The host hears no beat for 25 s and
    # closes the guest's connection; its roll call goes out on that connection and ends about 6 s later. The guest
    # wakes during the roll call. It has sent no beat for 28 s and announced nothing, so it leaves the connection at
    # once and rejoins (CoopHeartbeat.CheckOwnBlock). The host ignores an answer that comes on the closed connection
    # (CoopRole.OnHere); the roll call ends with player 1 gone, and its soldiers wait for it until it is back.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitline ago. Their soldiers wait",
                                     "1|@waittoast is back", "2|@endturn", "1|@waitmyturn", "2|@endturn",
                                     "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitloading connection lost", "1|@waitmyturn", "2|@endturn",
                      "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "A", "player 1 watches the mission", 28)], timeout=1500))
    result.check({
        "A": ["heartbeat: no word from player 1 for", DROP_WAIT,
              "player 1 is back and has loaded the mission after"],
        "B": [WOKE_DROP, HOST_LEFT, "entering the mission as a watcher", "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost="], "B": ["heartbeat: no word from the host"]},
        also=delay_problems(result.outdir, "A", result.logs["A"], DROP_WAIT, 25, 40)
        + delay_problems(result.outdir, "B", result.logs["B"], HOST_LEFT, 26, 38))


def test_heartbeat_host_frozen(play):
    # The host's game freezes for 45 s on the Avenger with its guest there. The guest's status line says that the host
    # is not responding (CoopHeartbeat.Late, NOT_RESPONDING_AFTER). The guest hears no beat for 25 s: it drops
    # the connection, shows "Connection lost" and that the named host stopped responding, and reconnects; no toast
    # repeats the screen. The woken host reads the guest's close and its new hello 0.03 s apart (run
    # 20261201-234541-test_heartbeat_host_frozen-4x29ts53), gives the guest its slot back and sends it the campaign,
    # which the guest loads.
    result = play(Scenario({
        "A": HOST + ["1|@waitguests 1", "2|@netinfo", "1|@waitloaded 2", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitloading connection lost", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("A", "A", "net server=", 45)], timeout=900))
    result.check({
        "A": ["a connection closed: roll call", "partner reconnected: player slot 1"],
        "B": ["heartbeat: no word from the host for", "guest: lost the host", HOST_LEFT,
              " stopped responding", "guest: reconnected, given player 1"],
    }, forbid={"B": ["toast: Lost the connection to"]}, also=delay_problems(result.outdir, "B", result.logs["B"], HOST_LEFT, 23, 35)
        + delay_problems(result.outdir, "B", result.logs["B"], NOT_RESPONDING, *NOT_RESPONDING_AFTER))


def test_heartbeat_guest_unheard(play):
    # The host stops hearing the guest's beats once it watches the host's first turn (@ignorebeats, as if the guest's
    # sends were lost on the way), while the host's beats reach the guest: live game 2026-12-05, where the host closed
    # the guest after 25 s of silence and the guest waited with nothing on screen. Each host beat reports the last beat
    # it heard from the guest. The guest's oldest unheard beat is 10 s old (DeafSeconds) at a host beat 10 to 14 s after
    # the host stopped hearing, so the guest leaves the connection (CoopHeartbeat.CheckDeaf), shows "Connection lost",
    # and rejoins the mission before the host's 25 s run out. The host holds its soldiers in the drop wait,
    # hears the rejoined guest again (a new connection ends @ignorebeats), and hands it its turn in the round.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@ignorebeats 1 60",
                                     "1|@waittoast is back", "2|@endturn", "1|@waitmyturn", "2|@endturn",
                                     "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitloading connection lost", "1|@waitmyturn",
                      "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    ignored = wall_time(result.logs["A"], UNHEARD_FROM)
    deaf = wall_time(result.logs["B"], DEAF_DROP)
    seconds = (deaf - ignored).total_seconds() if ignored and deaf else None
    result.check({
        "A": [UNHEARD_FROM, DROP_WAIT, "player 1 is back and has loaded the mission after"],
        "B": [DEAF_DROP, "guest: lost the host", HOST_LEFT, "entering the mission as a watcher",
              "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost=", "heartbeat: no word from player 1"], "B": ["heartbeat: no word from the host"]},
        also=[] if seconds is not None and 9 <= seconds <= 16 else
        [f"B: {DEAF_DROP!r} {seconds} s after the host stopped hearing it; expected 9 to 16 s"])


def test_heartbeat_slow_load(play):
    # The guest's game freezes for 40 s as it starts to load the mission map, after it told the host that it loads a
    # map: a load longer than the 25 s silence. The host hears no beat in that time and keeps the guest, which takes its
    # turn once its map is up. The host's status line never calls the loading guest unresponsive.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "B", "loading the host's mission as a watcher:", 40)], timeout=1200))
    silences = [int(s) for s in BEAT_AGAIN.findall(result.logs["A"])]
    result.check({
        "A": ["heartbeat: player 1: a map load"],
        "B": ["turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["heartbeat: no word from player 1", "guest slot 1 disconnected", NOT_RESPONDING]},
        also=[] if any(s > 25 for s in silences) else
        [f"A: no silence of the guest longer than 25 s (beats again after {silences} s)"])


def test_heartbeat_stale_merge(play):
    # The guest takes the baton, gives the campaign an engineer and holds the batch for 10 s (@holdbatch). Its game
    # freezes for 31 s as the hold starts, so the host closes its connection (after 25 s of silence, or sooner when the
    # engine closes it: run 20261202-103907-test_heartbeat_stale_merge-0gbf4i_w, 19 s). The woken guest leaves the
    # connection and keeps its batch (CoopHeartbeat.CheckOwnBlock, HostLive); the batch is cleared when the connection
    # closes. The host never receives the merge. The host closes the campaign's opening alerts first: an open edit
    # screen holds the baton back (test_avenger_autosave). It signals after its last alert close, and the guest waits
    # for the signal before it asks.
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens",
                                   "1|@closescreen UIAlert", "1|@signal", "2|@screens", "1|@waitprompt",
                                   "1|@batonanswer yes", "1|@waitloaded 2", "1|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitsignal 120", "1|@ask", "1|@waitbaton", "1|@holdbatch 10", "1|GiveEngineer",
                                    "1|@waitloading connection lost", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "B", "test: holding the batch of", 31)], timeout=1200))
    result.check({
        "A": ["a connection closed: roll call"],
        "B": [WOKE_DROP, "guest: reconnected, given player 1"],
    }, forbid={"A": ["received merge state"]})


def test_heartbeat_stale_tactical_commands(play):
    # The host ignores the mission end, the transfer, the kismet state and the switch of a slot it does not have
    # connected, as it ignores the commands of a guest whose connection closed. B sends them with slot 2 (no player 2 is
    # connected) on its turn (@sendcmd), then ends its turn: the host runs no mission end, no transfer and no switch, and
    # gets its turn back. Both compare the campaign in B's next turn (scenario_lint.handover_fp_problems).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn", "2|@endturn",
                                      "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@sendcmd CoopMissionEnd 2 0 0", "1|@sendcmd CoopTransfer 2",
                      "1|@sendcmd CoopKismet 2 0 0", "1|@sendcmd CoopSwitchTurn 2 0 0 0 0", "2|@endturn",
                      "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=900))
    result.check({
        "A": ["host: CoopMissionEnd of player 2 ignored: its connection is not live",
              "host: CoopTransfer of player 2 ignored: its connection is not live",
              "host: CoopKismet of player 2 ignored: its connection is not live",
              "host: CoopSwitchTurn of player 2 ignored: its connection is not live"],
    }, forbid={"A": ["mission ended on player", "transfer to"]})


def test_heartbeat_handoff_frozen(play):
    # The guest hands its turn to the host, and its game freezes for 30 s once its frames are sent, before the host's ack
    # is read. The host closes its connection and starts the drop wait. The guest wakes and leaves the connection before
    # its ack wait ends, so it sends no kismet state and no switch on the closed connection (a stale one is ignored:
    # test_heartbeat_stale_tactical_commands). It rejoins and plays its turn again.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn",
                                     "1|@waitline ago. Their soldiers wait",
                                     "1|@waittoast is back", "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@waitloading connection lost",
                      "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, freezes=[("B", "B", "handoff: partial history sent", 30)], timeout=1500))
    result.check({
        "A": ["heartbeat: no word from player 1 for", DROP_WAIT],
        "B": [WOKE_DROP, "guest: reconnected, given player 1"],
    })


def test_heartbeat_load_failed(play):
    # The host picks a save on the pause menu's Load screen and accepts the question about the lost progress: its game
    # tells the guest that it loads a save and closes its server for the load. The save is cut in half and fails to
    # read, so the load does not start: the host's game ends the announced load and opens its server again
    # (UIScreenListener_CoopPauseMenu.WatchLoad, CoopLink.HostReopenAfterFailedLoad). The guest, sent to the main menu
    # by the close, rejoins the host's Avenger, and the host sends it the campaign once it is back. The first play saves
    # a campaign and cuts the save.
    saved = play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "1|@save", "1|@histinfo"]}, timeout=600))
    folder = fixtures.store(saved, "A", "loadfail", {"missions": 0})
    info = fixtures.load("loadfail")
    save = folder / info["file"]
    data = save.read_bytes()
    save.write_bytes(data[:len(data) // 2])
    # the cut save must not pass for a usable one: coopkit.scriptunit reads every fixture whose fp_format is current
    info["fp_format"] = 0
    (folder / fixtures.INFO).write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER] + HOST_LOAD
             + ["1|@loadscreenpick save_Fixture loadfail", "1|@dialogok", "3|@dialogok", "3|@dialogok",
                "2|@closescreen UILoadGame", "1|@closescreen UIPauseMenu", "1|@waitguests 1", "1|@waitloaded 2",
                "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange", "1|@waitstrategy", "1|@waitfp 300", "1|@histinfo"],
    }, fixtures={"A": "loadfail"}, start_after=LOAD_JOIN, timeout=900))
    result.check({
        "A": HOST_LOADS + ["pause menu: the load did not start",
                           "host: the load did not start: the server reopened on this map",
                           "host: waiting for the guests connected at the load [1] on the same Avenger",
                           "host: guests back [1] of [1] : sending the campaign"],
        "B": GUEST_SEES_LOAD + ["entering the Avenger with the host's campaign"],
    }, forbid={"B": ["heartbeat: no word from the host"]})


def test_heartbeat_host_load(play):
    # The host loads a save from the pause menu on the Avenger with its guest connected. It tells the guest that it
    # loads a save (CoopLeaving, KIND_LOAD) and closes its server for the load (CoopLink.HostCloseForLoad): a save can
    # hold another day or another map, which a guest gets whole only by rejoining. The guest leaves the Avenger for the
    # main menu, where its screen says that the host is loading a save and that it rejoins once the save has loaded
    # (@shot), and reconnects. The host hosts again after the load and waits for the guest of the load: the campaign
    # goes out once, when it is back (CoopLink.AwaitLoadGuests; CoopTest_HostLoadWaitsForGuests has two guests). The
    # guest joins once the host's Load screen is built.
    shot = Shots()
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "1|@save"] + HOST_LOAD
             + ["1|@loadscreenpicksaved", "1|@dialogok", "1|@waitstrategy", "1|@waitguests 1", "1|@waitloaded 2",
                "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange",
                      shot("B", "host-loading", 4, shows=(LOADING + r"\S.* IS LOADING A SAVE",
                                                          MISSION + r"\S.* is loading a save",
                                                          HINT + "You rejoin once the save has loaded.",
                                                          STOP + "Stop waiting")),
                      "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, start_after=LOAD_JOIN, timeout=900))
    # the join before the load sent the campaign too ("mods match: sending the campaign history now")
    sends = result.logs.get("A", "").split(HOST_LOADS[1], 1)[-1].count(": sending the campaign")
    result.check({
        "A": HOST_LOADS + ["host: co-op campaign loaded on the Avenger: hosting again",
                           "host: waiting for the guests connected at the load [1] on the Avenger",
                           "host: guests back [1] of [1] : sending the campaign"],
        "B": GUEST_SEES_LOAD + ["entering the Avenger with the host's campaign"],
    }, forbid={"B": ["heartbeat: no word from the host"]},
        also=shot.save(result) + shot.problems(result)
        + ([] if sends == 1 else [f"A: the campaign went out {sends} times after the load, expected once"]))


def test_first_join_host_load(play):
    # A guest joins the campaign for the first time, and the host loads a save from its pause menu after it gave the
    # guest its slot but before the campaign went out: the guest holds its answer to the host's mod list
    # (@answerdelay), so no campaign goes out before the load. The host tells the guest that it loads a save and closes
    # its server for the load. The guest has no campaign; it waits on the "host is loading a save" screen and rejoins
    # (CoopLink.GuestLostHost), and the host sends the campaign once its guest of the load is back. No toast of the load
    # (v0.2.10 has none; CoopTest_FirstJoinWaitsForHost): it came up on the Avenger 7 s after the rejoin (run
    # 20261207-203247-test_first_join_host_load-7tyly0dw). Break: the
    # join's screen goes with the connection and the guest sits on the main menu while the host waits for it (run
    # 20261207-191326-test_saveload-gbumepu_, guest: "this game rejoins once the save has loaded", then nothing).
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "1|@save", "1|@waitconn",
              "1|@pausemenu", "1|@pausepick Load Game", "1|@screens", "1|@loadscreenpicksaved", "1|@dialogok",
              "1|@waitstrategy", "1|@waitguests 1", "1|@waitloaded 1", "1|@sendfp", "1|@histinfo"],
        "B": ["1|@answerdelay 30"] + GUEST[:1] + ["1|@waitloading is loading a save", "1|@answerdelay 0",
                                                  "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, start_after={"B": ("A", "save slot=")}, timeout=900))
    result.check({
        "A": HOST_LOADS + ["host: waiting for the guests connected at the load [1] on the Avenger",
                           "host: guests back [1] of [1] : sending the campaign"],
        "B": ["test: the answer goes out in 30 s (TestAnswerDelay)",
              "guest: lost the host during the join, before the campaign came, as player 1 (it loads a save): waits"
              " for the host and rejoins, as a guest whose host left",
              GUEST_SEES_LOAD[0], HOST_LEFT, "guest: reconnected, given player 1",
              "entering the Avenger with the host's campaign"],
    }, forbid={"B": ["mission loading: end (the connection to the host closed during the join)"]})


@pytest.mark.parametrize("how", ["pausemenu", "kept"])
def test_host_load_mission(play, how):
    # The host loads a save of the running mission while its guest watches the mission. In the live game of 2026-12-06
    # the server stayed open through such a load: the host did not host again, and its guest never got the loaded
    # mission while the host's game waited for it. pausemenu: the host loads from its pause menu's Load screen; it tells
    # the guest that it loads a save and closes its server for the load, and hosts again in the loaded mission without
    # the hosting dialog (the guest comes back by itself). The guest joins the running mission once the host's Load
    # screen is built. kept: the host loads with @loadsaved, a load that keeps the server open, as the quick load key
    # does (run 20261207-012046-test_load_kept_contexts: the guest never got the loaded mission); after the load the
    # host tells the guest, closes its server and opens it again (CoopLink.HostLoadedKeptOpen). Either way the guest
    # leaves the mission map for the main menu ("<Host> is loading a save") and reconnects, and the host sends the
    # mission once its guest of the load is back. Then the fingerprints are compared in the guest's next turn, whose
    # hand-over brings the host's and the aliens' frames.
    kept = how == "kept"
    if kept:
        host = HOST + [SQUAD[0], SQUAD[2]] + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@save", "1|@loadsaved",
                                                       "1|@waittactical", "1|@waitmyturn", "1|@waitloaded 3"]
        guest = GUEST + ["1|@waittactical"]
        lines = [HOST_LOADS[0], "with the server open (not from the pause menu's Load screen);",
                 "host: mission ready after a load with the server open: the guests get it once they rejoin,",
                 "host: the server closed after the load on a mission; it opens again in",
                 "host: a save loaded with the server open: the server reopened on this map"]
        # the guest was on its way at the launch, so the first turn waits for it and splits the squad (CoopSquadSplit):
        # the save has the guest's soldiers, and the guest's turn follows the host's (runs
        # 20261209-215319-test_host_load_mission[kept]-8awxm860, 20261209-231346-...-0nd52i4x: the guest got the turn
        # and nothing ended it)
        ends = (["2|@endturn", "1|@sendfp", "1|@histinfo"], ["1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"])
    else:
        # The host loads once its guest watches the mission (@waitwatchers 1): the guest's "map loaded" (@waitloaded 1)
        # comes before its mission map shows, and a load in between reaches the guest during its own load (run
        # 20261211-094119-test_host_load_mission[pausemenu]-sn581gxw, 0.5 s before its map showed).
        host = (["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, SQUAD[0], SQUAD[2]] + LAUNCH
                + ["1|@waitmyturn", "1|@save"] + HOST_LOAD + ["1|@waitwatchers 1"]
                + ["1|@loadscreenpicksaved", "1|@dialogok", "1|@waittactical", "1|@waitmyturn", "1|@waitloaded 2"])
        guest = ["1|@connect 127.0.0.1 {port}", "1|@waittactical"]
        lines = HOST_LOADS + ["host: co-op campaign loaded on a mission: hosting again",
                              "host: no hosting dialog after a load from the pause menu"]
        # the guest joins after the first turn began, so the squad split comes with the host's next turn, and the guest
        # gets the aliens' frames only with the hand-over that ends it (run
        # 20261211-012457-test_host_load_mission[pausemenu]-es3hd_mw compared earlier: a will roll in the aliens' turn
        # changed the host's soldiers)
        ends = (["2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp", "1|@histinfo"],
                ["1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"])
    result = play(Scenario({
        "A": host + ends[0],
        "B": guest + ["1|@waitmapchange", "1|@waitloading is loading a save", "1|@waittactical"] + ends[1],
    }, start_after={} if kept else LOAD_JOIN, timeout=1500))
    watched = result.logs.get("B", "").count("loading the host's mission as a watcher:")
    result.check({
        "A": lines + ["host: waiting for the guests connected at the load [1] on a mission",
                      "host: guests back [1] of [1] : sending the mission"],
        "B": GUEST_SEES_LOAD,
    }, forbid={"A": ["alien=0 lost=", "host: hosting dialog opened in the mission"],
               "B": ["heartbeat: no word from the host", "Accessed None 'PRES'"]},
        also=[] if watched >= 2 else [f"B: loaded the host's mission {watched} times; expected before and after the load"])


def test_heartbeat_reconnect_no_limit(play):
    # The host's game freezes for 90 s. The guest hears no beat for 25 s, counts the host as gone and reconnects with no
    # time limit: its status line says that the host stopped responding and that it rejoins. Its attempt at the frozen host stays open
    # and connects when the host wakes; the guest gets its slot back and the campaign again. (Up to v0.2.8 the guest
    # gave up at a deadline with the attempt under way.)
    result = play(Scenario({
        "A": HOST + ["1|@waitguests 1", "1|@netinfo", "1|@waitjoins 2", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitline stopped responding. You rejoin", "1|@waitfp 300", "1|@histinfo"],
    }, freezes=[("A", "A", "net server=", 90)], timeout=900))
    result.check({
        "B": ["reconnecting with no time limit, until it connects or the player presses Stop waiting",
              "guest: reconnected, given player 1"],
    }, also=delay_problems(result.outdir, "B", result.logs["B"], "guest: reconnected, given player", 85, 200))


def test_heartbeat_host_send_frozen(play):
    # The host's game blocks for 30 s as it writes the campaign's whole history for its joining guest, the way a 62 MB
    # history blocks it for 13 s. The runner freezes the host once the guest hears the announcement (a freeze that
    # starts on the host's own line begins after the write, which is short here). The host announced the send first
    # (PHASE_SENDING), so the guest waits for it, does not count the host as gone after 25 s of silence, and does not
    # call it unresponsive.
    result = play(Scenario({
        "A": HOST + ["1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitfp 300", "1|@histinfo"],
    }, freezes=[("A", "B", "heartbeat: player 0: a history send", 30)], timeout=900))
    result.check({
        "A": ["heartbeat: told the partners: a history send"],
        "B": ["heartbeat: player 0: a history send", "heartbeat: player 0: a history send is over"],
    }, forbid={"B": ["heartbeat: no word from the host", NOT_RESPONDING]})


def test_restart_mission(play):
    # The host picks Restart Mission on the pause menu in its first turn. The mission is built again, and a mission
    # built with a connection open has no aliens, so the host closes the server as for a launch
    # (CoopLink.HostCloseForRestart): the guest gets the loading screen, rejoins at the host's first turn and plays
    # its turn on the rebuilt mission. Both compare the campaign in the guest's next turn: its fingerprint right after
    # its @endturn missed the aliens' turn the host's held (run 20261209-062818-test_restart_mission-jirvciad: three
    # will rolls in the aliens' turn, and the final fingerprints differed in sol:).
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@pausemenu", "1|@restartdialog", "1|@dialogok",
                                      "1|@waittactical", "1|@missionstart", "1|@waitmyturn",
                                      "1|@waitloaded 3", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
                                      "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmapchange", "1|@waittactical", "1|@waitmyturn", "2|@endturn",
                      "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1800))
    result.check({
        "A": ["host: Restart Mission: the server closes while the mission is built again",
              "host: connection closed while the mission is built", "host: mission built, server reopened"],
        "B": ["the host is building the mission; the connection closes until its first turn",
              "entering the mission as a watcher", "turn banner: YOUR TURN (player 1)"],
    }, forbid={"A": ["alien=0 lost="], "B": ["heartbeat: no word from the host"]})


# Ann's move without the token in a shared turn (CoopSharedTurn.MayCommit)
HOST_MOVE = "commit allowed: player 0 took the free token: StandardMove"
# the end of the host's wait for its guests' show of an action (CoopSharedTurn), and a guest's answer to the host's
# show query (CoopSharedTurn.SendShown)
HOST_SHOWN = re.compile(r"CoopShared: shared turn: every watching guest has shown frames up to (\d+) after")
GUEST_SHOWN = re.compile(r"CoopShared: shown frames up to (\d+) \(query")
OPTIONS_PICKED = "pausepick Edit Options disabled=false"
OPTIONS_CLOSED = "closescreen UIOptionsPCScreen"


def options_show_problems(a: str, b: str) -> list[str]:
    """Ann moved twice, and between Bob's pick of Edit Options and the close of the Options screen Bob's copy showed
    the frames up to the last one Ann's host counted as shown after her second move."""
    moves = [m.start() for m in re.finditer(re.escape(HOST_MOVE), a)]
    if len(moves) < 2:
        return [f"A: {len(moves)} moves of Ann's, expected two"]
    host = HOST_SHOWN.search(a, moves[1])
    start = b.find(OPTIONS_PICKED)
    end = b.find(OPTIONS_CLOSED, start)
    if host is None or start < 0 or end < 0:
        return [f"no show of Ann's second move ({host is not None}), or no Options screen on B picked ({start}) and "
                f"closed ({end})"]
    shown = [int(n) for n in GUEST_SHOWN.findall(b, start, end)]
    if not shown or max(shown) < int(host.group(1)):
        return [f"B: showed frames up to {max(shown, default=None)} with its Options screen open; Ann's second move "
                f"was shown up to frame {host.group(1)}"]
    return []


def test_guest_options_mission(play):
    # Live game of v0.3.1 (2026-12-10): the guest opened Edit Options on its pause menu in a shared turn; its game
    # received the host's frames but showed none until the menu closed, and the host waited 22 s for its show of
    # frame 773. A mission with its connection open runs on under the pause menu (UIScreenListener_CoopPauseMenu).
    # 1. The shared turn has begun and nobody acts (@waitshared on both). Bob opens the pause menu and its Options
    #    screen, then signals Ann.
    # 2. Ann moves twice. Each move waits for Bob's show of it (@waitshared), which Bob's copy gives with its Options
    #    screen open, so the host never stops waiting for him (ShownWaitSeconds), and Ann's second move goes out.
    # 3. Ann signals; Bob closes the Options screen, still open, and the pause menu.
    result = play(Scenario({
        "A": HOST + ["1|@turnmode shared"] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@waitsignal 600", "1|@move owner:0 2",
           "1|@waitshared", "1|@move owner:0 2", "1|@waitshared", "1|@signal", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@pausemenu", "1|@pausepick Edit Options",
                      "1|@waitscreen UIOptionsPCScreen 60", "1|@signal", "1|@waitsignal 600",
                      "1|@closescreen UIOptionsPCScreen", "1|@closescreen UIPauseMenu", "1|@histinfo"],
    }, timeout=1200))
    result.check({"A": ["turn mode of this mission: shared"], "B": [OPTIONS_CLOSED]},
                 forbid={"A": ["shared turn: stopped waiting after"], "B": [f"{OPTIONS_CLOSED} not open"]},
                 also=options_show_problems(result.logs.get("A", ""), result.logs.get("B", "")))
