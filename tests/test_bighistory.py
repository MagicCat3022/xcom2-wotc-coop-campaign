"""A long campaign: the host's history is grown far past the size (about 680 KB) above which a whole history
queued at once never arrives (CoopHistoryPacer)."""
import re

from coopkit.runner import Scenario
from tests.test_strategy import GUEST, PER_PLAYER

HISTORY_KB = 4300
# the host grows its campaign before it opens the server; the guest keeps trying to join meanwhile
GROWN_HOST = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", PER_PLAYER,
              "1|@waitconn", "1|@waitloaded 1"]


def test_bighistory_join(play):
    # A guest joins a campaign whose history is over 4 MB and gets all of it. During the transfer its screen shows
    # its steps, a bar filled by the share of the campaign it has received, and Cancel, with no address and no data
    # size (@shot logs each co-op text and button drawn, and its screen).
    result = play(Scenario({
        "A": GROWN_HOST + ["3|@sendfp", "1|@histinfo"],
        "B": GUEST[:1] + ["1|@waitline Loading the campaign", "1|@shot", "1|@waitstrategy", "1|@waitfp 600",
                          "1|@histinfo"],
    }, timeout=600))
    grown = re.findall(r"growhistory: history (\d+) KB", result.logs["A"])
    assert grown and int(grown[-1]) >= 4096, f"{result.outdir}: history not grown to 4 MB: {grown}"
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["mods match: sending the campaign history", "history transfer done:"],
        "B": ["entering Avenger as mirror", "wait Line met", "shot: drawn CoopLoadingStop on CoopLoadingScreen: Cancel"],
    }, match={"B": [r"shot: drawn CoopLoadingStep\d on CoopLoadingScreen: Contacting \S.* \[x\]",
                    r"shot: drawn CoopLoadingStep\d on CoopLoadingScreen: Loading the campaign\.\.\. \[ \]",
                    r"shot: drawn CoopLoadingProgress on CoopLoadingScreen: (3[3-9]|[4-6]\d)%"]})


def test_bighistory_restart(play):
    # The host grows the campaign, makes it a co-op one, saves and quits. The runner starts it again: it loads that
    # save and hosts again by itself (bAutoHostOnLoad). A guest that never held this campaign joins only then, so
    # the first send after the load is a whole history of over 4 MB. The loaded history can be about 230 KB smaller
    # than the grown one (run 20261209-023424-test_bighistory_restart-3enma2wa: grown 4309 KB, sent 4078 KB), so this
    # test grows 400 KB more.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB + 400}", "1|@hostcoop {port}", PER_PLAYER,
              "1|@save", "1|@quit"],
        "B": GUEST + ["1|@waitfp 600", "1|@histinfo"],
    }, restart={
        "A": ["1|@port {port}", "2|@loadfile {saved}", "1|@waitstrategy", "1|@waitguests 1", "3|@sendfp", "1|@histinfo"],
    }, start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")}, timeout=900))
    sent = [float(kb) for kb in re.findall(r"Wrote entire history to network queue: ([\d.]+) kb", result.logs["A"])]
    assert sent and sent[0] >= 4096, f"{result.outdir}: first send after the load not over 4 MB: {sent}"
    result.check({
        "A1": ["growhistory: history"],
        "A": ["host: co-op campaign loaded on the Avenger: hosting again", "mods match: sending the campaign history",
              "history transfer done:"],
        "B": ["entering Avenger as mirror"],
    }, match={"A1": [r"save done slot=\d+ ok=true"]}, also=result.reload_problems("A"))


QUIT_KB = 12288


def test_bighistory_guestquits(play):
    # Two guests join a 12 MB campaign together, so one paced send goes to both. C quits after four batches and
    # stays offline. The host drops that transfer and sends the campaign again; B, still connected, throws away the
    # pieces it got and takes the new send, without reconnecting (its watchdog reconnects 150 s after the last batch).
    # @indata logs the history pieces B holds after C left.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {QUIT_KB}", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3",
              "1|@waitguests 1", "3|@sendfp", "1|@histinfo"],
        # B logs the pieces it holds 15 s and 45 s after C quit: the host's new send comes in between
        "B": GUEST[:1] + ["1|@waitmarks 4", "15|@indata", "30|@indata", "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"],
        "C": GUEST[:1] + ["1|@waitmarks 4", "0.01|@quit"],
    }, apart=("C",), timeout=1200))
    joins = re.findall(r"partner joined: player slot (\d)", result.logs["A"])
    result.check({
        "A": ["history transfer dropped: a connection closed",
              "host: the campaign history transfer was dropped: it goes out again to the guests still connected",
              "sending the held campaign history", "history transfer done:"],
        "B": ["guest: the host dropped the history it was sending: removed", "entering Avenger as mirror"],
    }, forbid={"B": ["guest: no history", "Out of Order"]},
       also=[] if sorted(joins) == ["1", "2"] else [f"A: joins {joins}, not player 1 and player 2 once each"])
