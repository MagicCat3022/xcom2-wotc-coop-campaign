"""Players who leave from the pause menu, and what a guest's screens say at the end of a mission. A hosts, B joins as a
guest.

A player who accepts Exit to Main Menu or Quit to Desktop tells the others first (CoopLeaving). The host's exit to the
main menu is often a reload: its guest keeps reconnecting and rejoins the loaded save by itself. The host's quit ends
the session: the guest goes to the main menu and a dialog says so. A guest's exit of either kind ends its own session:
in a mission the host plays its soldiers at once. A crash or a lost network sends nothing, and the waits for a dropped
player stay (tests/test_restart.py).

A guest never sees the host's mission summary or after-action report: the host sends the result and the news on each
guest's soldiers with the return (CoopMissionReport), and the guest's return screen shows them. A launch or a return
that has taken 2 minutes offers Stop waiting.

Each @shot has a label: a run writes it as <run folder>\\guide\\<label>.png (tests/test_guide.py's Shots), and each
shot names the co-op texts it must draw.
"""
import re

import pytest

from coopkit.runner import Scenario
from tests.test_guide import DIALOG, LOADING, STOP, TOAST, Shots, drawn
from tests.test_mission import LAUNCH, SQUAD
from tests.test_strategy import GUEST, HOST

MISSION = drawn("CoopLoadingMission", "CoopLoadingScreen", "")
REPORT = drawn("CoopLoadingReport", "CoopLoadingScreen", "")
HINT = drawn("CoopLoadingHint", "CoopLoadingScreen", "")
DIALOG_TEXT = drawn("DialogText", "UIDialogueBox", "")


def attempts_after(log: str, line: str) -> list[str]:
    """The guest's connection attempts after the first `line` of its log (none when the line is missing)."""
    at = log.find(line)
    return [] if at < 0 else re.findall(r"guest: connecting to \S+", log[at:])


def test_host_menu_reload(play):
    # The host saves on the Avenger, exits to the main menu from its pause menu and loads that save. Its guest leaves
    # the Avenger for the main menu: its "the host left" screen names the host, says that the guest rejoins once the
    # host loads a save, and offers Stop waiting (@shot). The guest rejoins the loaded save with no step of its own.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + ["1|@save", "1|@pausemenu", "1|@pausepick Exit to Main Menu", "1|@dialogok",
                     "25|@loadsaved", "1|@waitstrategy", "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitmapchange",
                      shot("B", "host-at-menu", 6, shows=(LOADING + "THE HOST LEFT", MISSION + r"\S.* went to the main menu",
                                                         HINT + "You rejoin when they load a save.",
                                                         STOP + "Stop waiting")),
                      "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
    }, normal_graphics=True, timeout=900))
    result.check({
        "A": ["told the others: this player leaves (exit to the main menu)",
              "host: co-op campaign loaded on the Avenger: hosting again"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)",
              "guest: reconnected, given player 1", "entering the Avenger with the host's campaign"],
    }, forbid={"B": ["toast: Lost the host - reconnecting...", "the host quit the game: no reconnect"]},
        also=shot.save(result) + shot.problems(result))


@pytest.mark.parametrize("where", ["avenger", "mission"])
def test_host_quit(play, where):
    # The host quits to the desktop from its pause menu, on the Avenger or in the mission's first turn. That ends the
    # session: its guest leaves for the main menu with no connection attempt, and a dialog there says that the host
    # ended the session (@shot); the guest closes it.
    shot = Shots()
    mission = SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2"] if where == "mission" else []
    result = play(Scenario({
        "A": HOST + mission + ["1|@histinfo", "2|@pausemenu", "1|@pausepick Quit to Desktop", "1|@dialogok"],
        "B": GUEST + (["1|@waittactical"] if where == "mission" else [])
        + ["1|@waitmapchange", "1|@waitdialog Co-op session ended",
           shot("B", f"host-quit-{where}", 1, shows=(DIALOG + "Co-op session ended", DIALOG_TEXT + r"\S.* ended the session\.")),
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
        + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waittoast soldiers until they are back",
           shot("A", "guest-left-mission", 0.5, shows=(TOAST + r"You play \S.*'s soldiers until they are back",)),
           "1|@waitmyturn", "1|@groups", "2|@endturn", "1|@waitmyturn", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@pausemenu", "1|@pausepick Exit to Main Menu",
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
    # The guest's return screen names the result with no button at first (@shot), offers Stop waiting after 2 minutes
    # (@shot), and the click closes it (@shot); the guest makes no connection attempt after the click.
    shot = Shots()
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@winmission",
                                      "1|@waitscreen UIMissionSummary 300", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@passturns",
                      shot("B", "return-waiting", 10, shows=(LOADING + "THE HOST IS RETURNING TO THE AVENGER",
                                                             MISSION + "Mission successful"), hides=(STOP,)),
                      shot("B", "return-stop-waiting", 115, shows=(STOP + "Stop waiting",)),
                      "1|@clickui CoopLoadingStop", shot("B", "return-stopped", 3, hides=(LOADING,)), "20|@netinfo"],
    }, apart=("B",), timeout=1200))
    attempts = attempts_after(result.logs["B"], "guest: stopped (the player stopped waiting for the host)")
    result.check({
        "B": ["mission report: result Mission successful", "loading screen: Stop waiting pressed",
              "guest: stopped (the player stopped waiting for the host): no more connection attempts"],
    }, also=shot.save(result) + shot.problems(result)
        + ([f"B: connection attempts after Stop waiting: {attempts}"] if attempts else []))


def test_return_report_failed(play):
    # The host's mission goes wrong for the guest's soldiers: its faction soldier (the newest) gets the kills for the
    # next rank and loses health (@addkills, @damage), its rookie takes a lethal hit, and the host loses the mission
    # (EndBattle false). The faction soldier still carries bRankedUp from its promotion at the campaign's start (the
    # game clears it after the report), so the report must not ask the game's CanRankUpSoldier. A lethal hit can leave
    # the rookie bleeding out (1 HP): on a lost mission that soldier dies on the way back, and the report says "killed"
    # either way. The guest shows neither the mission summary nor the after-action report: its return screen names the
    # result and lists the news on its soldiers (@shot), and the guest enters the Avenger as after any mission
    # (@screens, @shot).
    shot = Shots()
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@addkills newest:owner:1 10", "2|@damage newest:owner:1 2",
           "2|@damage owner:1 99", "2|EndBattle false", "1|@waitpostmission", "1|@waitloaded 3", "1|@sendfp",
           "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@passturns",
                      shot("B", "return-failed", 6, shows=(LOADING + "THE HOST IS RETURNING TO THE AVENGER",
                                                           MISSION + "Mission failed", REPORT + r".*: killed",
                                                           REPORT + r".*: promoted to \w+, wounded")),
                      "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo", "2|@screens",
                      shot("B", "avenger-after-failed", 1)],
    }, normal_graphics=True, timeout=1500))
    seen = [screen for screen in ("UIMissionSummary", "UIAfterAction") if screen in result.logs["B"]]
    result.check({
        "A": ["mission report: player 1:"],
        "B": ["mission report: result Mission failed with 2 line(s) on this player's soldiers"],
    }, match={"A": [r"addkills unit=\d+ owner=1 kills=\d+ rankedup=true rankup=true",
                    r"damage unit=\d+ owner=1 hp=[1-9]\d* dead=false", r"damage unit=\d+ owner=1 hp=[01] dead=\w+"]},
        also=shot.save(result) + shot.problems(result) + [f"B: the guest's log names {screen}" for screen in seen])
