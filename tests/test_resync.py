"""The resync on the Avenger (CoopResync): a guest whose campaign differs from the host's gets the host's whole campaign
and loads the Avenger with it, as a joining guest does.

@breaksync completes an objective on the guest's copy in place, with no frame, as some base-game code does: only that
guest's fingerprint moves, and nothing sends the change. Its DESYNC lines are expected (Scenario.desync); a DESYNC on any
other copy still fails the run.
"""
import re

from coopkit.runner import Scenario
from tests.test_strategy import BATON_RULES, GUEST, HOST, PER_PLAYER, departure_paused, pause_cover_problems

MIRROR = "entering Avenger as mirror"
# A guest on a running Avenger pauses the world before it opens the host's campaign (CoopDeparture). Without the pause
# the game's sound callback could read the world that LoadMap had just cleared: C, which was in sync, crashed so at its
# resync load (run 20261206-054813-test_resync_three-39_rxw3j, dump XCom2.exe.50808: XCom2.exe+0x6d0695, GWorld null).
# The pause runs under the game's loading movie, which starts when the campaign has come (CoopDeparture.Cover): before,
# the guest's Avenger stood still for the pause.
ENTER_DEPARTURE = r"opening the Avenger with the host's campaign \(CoopTacticalNet\.EnterAvengerAsGuest\)"
ENTER_PAUSED = departure_paused(ENTER_DEPARTURE)


def counts(text: str, wanted: dict[str, int], key: str) -> list[str]:
    """A problem for each line this log does not hold exactly the wanted number of times."""
    return [f"{key}: {line!r} {text.count(line)} times, {n} expected" for line, n in wanted.items() if text.count(line) != n]


def test_resync(play):
    # (a) The host's next batch shows the guest the difference (DESYNC): the guest asks for a resync, the host sends its
    # campaign, and the guest's fingerprint barrier is met once it has loaded it. (b) The guest breaks its copy again and
    # the host grants it the baton: the grant waits on the mismatch, the guest asks after 15 s, and takes the baton once
    # it has loaded the host's campaign (@waitbaton times out when it does not). The resynced guest then opens a screen,
    # runs the Geoscape (the host's clock follows), sends a batch and hands the baton back.
    # The host stops its Geoscape's clock first (@pause): a batch of the host's between the guest's second break and the
    # grant shows the guest the difference at once ("fingerprint differs after a batch"), and the grant's wait goes
    # untested. A start alert stopped that clock until the lab copies ran the Community Highlander; since then it runs,
    # and its hour frame went out with the grant (run 20261209-050734-test_resync-18ra8wi0).
    result = play(Scenario({
        # the host's batch and its grant each come after a @breaksync of the guest's, which no host step sees
        "A": BATON_RULES + HOST + ["1|@pause", "1|@sendfp", "20|GiveResource Supplies 10", "1|@waitresync 1",
                                   # the grant comes after the guest's second @breaksync
                                   "1|@sendfp", "20|@grant", "1|@waitresync 2", "1|@waitfp 300", "1|@batonreq",
                                   "1|@waitbaton", "1|GiveResource Supplies 5", "2|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitfp", "1|@breaksync", "1|@waitfp", "1|@breaksync", "1|@waitbaton",
                                    "1|@open research", "2|@screens", "1|@closescreen UIChooseResearch", "1|@geoscape",
                                    # the scan runs 5 s of real time, which the host's watched clock follows
                                    "3|@scan", "5|@pause", "1|@hud", "1|GiveEngineer", "2|@sendfp", "1|@waitnobaton",
                                    "1|@waitfp", "1|@histinfo"],
    }, desync=("B",), timeout=600))
    a, b = result.logs["A"], result.logs["B"]
    also = counts(b, {"resync done: in sync": 2, MIRROR: 3}, "B") + counts(a, {"resync sent": 2}, "A")
    # B takes the baton only after it asked for the resync the waiting grant needs
    grant_wait = b.find("resync requested: baton grant waited")
    if grant_wait < 0 or b.find("baton=mine", grant_wait) < 0:
        also.append("B: no baton=mine after its resync request for the waiting grant")
    result.check({
        "A": ["resync request from player 1: fingerprint differs after a batch",
              "resync request from player 1: baton grant waited", "resync: the host's baton grant stays in flight",
              "baton grant received epoch=2", "clock set to", "in sync"],
        "B": ["DESYNC remote=", "resync requested: fingerprint differs after a batch", "breaksync objective=",
              "resync: the host's campaign is coming", "screens UIChooseResearch", "baton granted epoch=2", "in sync"],
    }, also=also)


def test_resync_three(play):
    # Three players: B breaks its copy, C stays in sync. The host's next batch shows B the difference. The engine sends a
    # history to every connection, so B and C both load the host's campaign, each from its running Avenger after the
    # world's pause (ENTER_PAUSED: they joined from the main menu, so this is the resync's load), and from the
    # campaign's arrival to the Avenger's load each one's screen shows the loading movie (@coverwatch). C stays in sync
    # and playable: it opens the pause menu and the Geoscape after its load, and the host's next batch matches on both
    # guests.
    def guest(slot: int) -> list[str]:
        return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitfp"]

    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3", "1|@waitguests 2",
              # the host's batch comes after B's @breaksync, and its next after C's pause menu and Geoscape steps,
              # which no host step sees
              "1|@sendfp", "20|GiveResource Supplies 10", "1|@waitresync 2", "1|@sendfp", "30|GiveEngineer",
              "2|@sendfp", "1|@histinfo"],
        "B": guest(1) + ["0|@coverwatch 300", "1|@breaksync", "1|@waitfp", "1|@waitfp", "1|@histinfo"],
        "C": guest(2) + ["0|@coverwatch 300", "1|@waitresync 1", "1|@waitfp", "1|@pausemenu", "2|@screens", "1|@close",
                         "1|@geoscape", "2|@screens", "1|@hud", "1|@waitfp", "1|@histinfo"],
    }, desync=("B",), timeout=600))
    after = {key: result.logs[key][result.logs[key].find("resync done: in sync"):] for key in "BC"}
    also = counts(result.logs["A"], {"resync sent": 1}, "A")
    also += [f"{key}: no batch in sync after its resync" for key in "BC" if not re.search(r"\bin sync remote=", after[key])]
    also += [p for key in "BC" for p in pause_cover_problems(key, result.logs[key], ENTER_DEPARTURE)]
    result.check({
        "A": ["resync request from player 1: fingerprint differs after a batch", "resync: player 1 is in sync",
              "resync: player 2 is in sync"],
        "B": ["DESYNC remote=", "resync requested: fingerprint differs after a batch", "resync done: in sync"],
        "C": ["resync: the host's campaign is coming", "resync done: in sync", "screens UIPauseMenu",
              "screens UIStrategyMap"],
    }, match={"B": ENTER_PAUSED, "C": ENTER_PAUSED}, also=also)
