"""Players who leave from the pause menu, and what a guest's screens say at the end of a mission. A hosts, B joins as a
guest.

A player who accepts Exit to Main Menu or Quit to Desktop tells the others first (CoopLeaving). The host's exit to the
main menu is often a reload: its guest keeps reconnecting and rejoins the loaded save by itself. The host's quit ends
the session: the guest goes to the main menu and a dialog says so. A guest's exit of either kind ends its own session:
in a mission the host plays its soldiers at once. A crash or a lost network sends nothing, and the waits for a dropped
player stay (tests/test_restart.py).

A guest sees the game's own mission summary, return flight and after-action line-up with the host's data: the host sends
the result, the summary's numbers and the squad's statistics with the return (CoopMissionReport), the guest's summary and
return flight (CoopBriefingEnd) show them, and its line-up opens on the Avenger (CoopDebrief). A launch or a return that
has taken 2 minutes offers Stop waiting.

Each @shot has a label: a run writes it as <run folder>\\guide\\<label>.png (tests/test_guide.py's Shots), and each
shot names the co-op texts it must draw.
"""
import re

import pytest

from coopkit.runner import Scenario
from tests.test_debrief import HOST_END, lineup_problems, summary_problems
from tests.test_guide import DIALOG, LOADING, RETURN_FLIGHT, STOP, TOAST, TRIP_LINE, Shots, drawn
from tests.test_mission import LAUNCH, SQUAD
from tests.test_strategy import GUEST, HOST

MISSION = drawn("CoopLoadingMission", "CoopLoadingScreen", "")
HINT = drawn("CoopLoadingHint", "CoopLoadingScreen", "")
DIALOG_TEXT = drawn("DialogText", "UIDialogueBox", "")
# the loading screen's own screen, whatever it shows
SHOWN_LOADING = r"shot: shown CoopLoadingScreen"


def return_flight_line(result: str) -> str:
    """The guest's log line of its return flight that shows the host's result (CoopBriefingEnd)."""
    return f"drop-ship briefing: the return flight shows the host's result {result} of "


def attempts_after(log: str, line: str) -> list[str]:
    """The guest's connection attempts after the first `line` of its log (none when the line is missing)."""
    at = log.find(line)
    return [] if at < 0 else re.findall(r"guest: connecting to \S+", log[at:])


def test_host_menu_reload(play):
    # The host saves on the Avenger, exits to the main menu from its pause menu and loads that save. Its guest leaves
    # the Avenger for the main menu: its "the host left" screen names the host, says that the guest rejoins once the
    # host loads the campaign, and offers Stop waiting (@shot). The guest rejoins the loaded save with no step of its own.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + ["1|@save", "1|@pausemenu", "1|@pausepick Exit to Main Menu", "1|@dialogok",
                     # the host stays on its main menu while the guest gets there and shoots its "the host left" screen;
                     # no host step sees that
                     "25|@loadsaved", "1|@waitstrategy", "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange",
                      shot("B", "host-at-menu", 6, shows=(LOADING + r"\S.* LEFT", MISSION + r"\S.* went to the main menu",
                                                         HINT + r"You rejoin when \S.* loads the campaign\.",
                                                         STOP + "Stop waiting")),
                      "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, normal_graphics=True, timeout=900))
    result.check({
        "A": ["told the others: this player leaves (exit to the main menu)",
              "host: co-op campaign loaded on the Avenger: hosting again"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)",
              "guest: reconnected, given player 1", "entering the Avenger with the host's campaign"],
    }, forbid={"B": ["toast: Lost the connection to", "the host quit the game: no reconnect"]},
        also=shot.save(result) + shot.problems(result))


@pytest.mark.parametrize("where", ["avenger", "mission"])
def test_host_quit(play, where):
    # The host quits to the desktop from its pause menu, on the Avenger or in the mission's first turn. That ends the
    # session: its guest leaves for the main menu with no connection attempt, and a dialog there says that the host
    # quit the game and ended the session, and that the guest can join again once the host hosts (@shot); the guest
    # closes it.
    shot = Shots()
    mission = SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2"] if where == "mission" else []
    result = play(Scenario({
        "A": HOST + mission + ["1|@histinfo", "2|@pausemenu", "1|@pausepick Quit to Desktop", "1|@dialogok"],
        "B": GUEST + (["1|@waittactical"] if where == "mission" else [])
        + ["1|@waitmapchange", "1|@waitdialog Co-op session ended",
           shot("B", f"host-quit-{where}", 1, shows=(DIALOG + "Co-op session ended",
                                                     DIALOG_TEXT + r"\S.* quit the game and ended the session\. Join again")),
           # the guest makes no connection attempt in these 10 s, what @netinfo then shows
           "1|@dialogok", "10|@netinfo"],
    }, apart=("B",), normal_graphics=where == "avenger", timeout=1200 if where == "mission" else 600))
    attempts = attempts_after(result.logs["B"], "the host quit the game: no reconnect")
    result.check({
        "A": ["told the others: this player leaves (quit to the desktop)"],
        "B": ["the host quit the game: no reconnect",
              "session ended dialog:", "guest: stopped (the host ended the session): no more connection attempts"],
    }, forbid={"B": ["mission loading: begin (the host left)"]},
        also=shot.save(result) + shot.problems(result)
        + ([f"B: connection attempts after the host quit: {attempts}"] if attempts else []))


def test_guest_leaves_mission(play):
    # In its own turn of a mission the guest exits to the main menu from its pause menu. Its soldiers do not wait for
    # it: the host plays them at once and a toast says so (@shot). The guest stays on the main menu with no connection
    # attempt. Rounds: host group, guest group (the host plays it), aliens, host group.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waittoast play for them",
           shot("A", "guest-left-mission", 0.5, shows=(TOAST + r"\S.* left You play for them",)),
           "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@pausemenu", "1|@pausepick Exit to Main Menu",
                      # the guest makes no connection attempt in these 20 s, what @netinfo then shows
                      "1|@dialogok", "20|@netinfo"],
    }, apart=("B",), timeout=1200))
    attempts = attempts_after(result.logs["B"], "told the others: this player leaves")
    result.check({
        "A": ["player 1 said it leaves the game",
              "player 1 left from its pause menu: the host plays its soldiers until it is back",
              "guest slot 1 disconnected; the host controls its soldiers",
              "player 1 left during its turn: the host takes over initiative"],
        "B": ["told the others: this player leaves (exit to the main menu)"],
    }, forbid={"A": ["guest slot 1 disconnected; its soldiers wait for it in the mission"]},
        match={"A": [r"members=( \d+/1)+ runBy=0 remote=false <- ACTIVE"]},
        also=shot.save(result) + shot.problems(result)
        + ([f"B: connection attempts after its exit: {attempts}"] if attempts else []))


def test_return_stop_waiting(play):
    # The host wins a mission and stays on its mission summary: for the guest, a host whose game died on the way back.
    # The guest's return flight shows the host's result with the step under it and no button at first (@shot), offers
    # Stop waiting at the bottom left after 2 minutes (@shot), and the click closes it (@shot); the guest makes no
    # connection attempt after the click. The 2 minutes come from the loading screen's clock, which @loadclock moves on
    # (the boundary at 120 s is CoopTest_LoadingStopLabel's), so the run does not wait them out.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@winmission",
                                      "1|@waitscreen UIMissionSummary 300", "1|@histinfo"],
        # the return's briefing draws first on the mission map, during the leave's pause: wait for the map change, then
        # for the briefing on the shell map (run 20261209-145441-test_return_report_failed-zsovs3_d shot 0.2 s after the
        # load, run 20261211-001956-test_return_stop_waiting-dl_pjint before the leave)
        "B": GUEST + ["1|@waittactical", "1|@passturns", "0.2|@waitmapchange", "1|@waitdrawn CoopBriefingEnd 30",
                      shot("B", "return-waiting", 1, shows=(RETURN_FLIGHT, TRIP_LINE + r"\S"), hides=(STOP, LOADING)),
                      "1|@loadclock 120",
                      shot("B", "return-stop-waiting", 3, shows=(RETURN_FLIGHT, STOP + "Stop waiting")),
                      "1|@clickui CoopLoadingStop", shot("B", "return-stopped", 3, hides=(RETURN_FLIGHT, SHOWN_LOADING)),
                      # the guest makes no connection attempt in these 20 s after the click, what @netinfo then shows
                      "1|@loadclock off", "20|@netinfo"],
    }, apart=("B",), timeout=1200))
    attempts = attempts_after(result.logs["B"], "guest: stopped (the player stopped waiting for the host)")
    result.check({
        "B": ["mission report: Mission successful of mission", return_flight_line("Mission successful"),
              "loading screen: Stop waiting pressed", "loadclock: the loading screen's clock reads 120 s",
              "guest: stopped (the player stopped waiting for the host): no more connection attempts",
              "mission loading: drop-ship briefing CoopBriefingEnd removed: the trip is over"],
    }, also=shot.save(result) + shot.problems(result)
        + ([f"B: connection attempts after Stop waiting: {attempts}"] if attempts else []))


def test_return_report_failed(play):
    # The host's mission goes wrong for the guest's soldiers: its faction soldier (the newest) loses health, its rookie
    # takes a lethal hit, and the host loses the mission (EndBattle false). The guest's mission summary reads MISSION
    # FAILED with the host's numbers (@shot), its return flight shows the result (@shot), and its line-up on the
    # Avenger shows the host's cards (@shot). The host stops at its own line-up until the guest is back, so its cards are logged.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "2|@damage newest:owner:1 2", "2|@damage owner:1 99",
           "2|EndBattle false", "1|@waitpostmission UIAfterAction", "1|@waitloaded 3"] + HOST_END,
        "B": GUEST + ["1|@waittactical", "1|@passturns", "1|@waitscreen CoopMissionSummaryView 300",
                      shot("B", "summary-failed", 2, shows=(r"shot: screens .*CoopMissionSummaryView",)),
                      # the map change, then the briefing on the shell map, as in test_return_stop_waiting
                      "1|@endscreen", "0.2|@waitmapchange", "1|@waitdrawn CoopBriefingEnd 30",
                      shot("B", "return-failed", 1, shows=(RETURN_FLIGHT, TRIP_LINE + r"\S"), hides=(LOADING,)),
                      "1|@waitstrategy", "1|@waitpostmission UIAfterAction",
                      shot("B", "avenger-after-failed", 1, shows=(drawn(r"CoopLineupName\d", "CoopAfterActionView", ""),)),
                      "1|@waitpostmission", "1|@waitfp 600", "1|@histinfo"],
    }, end_screens=True, normal_graphics=True, timeout=1500))
    result.check({"B": ["mission report: Mission failed of mission", return_flight_line("Mission failed"),
                        "summary: shows MISSION FAILED;", "line-up: up for mission"]},
                 match={"A": [r"damage unit=\d+ owner=1 hp=[1-9]\d* dead=false",
                              r"damage unit=\d+ owner=1 hp=[01] dead=\w+"]},
                 also=shot.save(result) + shot.problems(result) + summary_problems(result, "B", "MISSION FAILED")
                 + lineup_problems(result, "B"))
