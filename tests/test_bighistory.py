"""A long campaign: the host's history is grown far past the size (about 680 KB) above which a whole history
queued at once never arrives (CoopHistoryPacer)."""
import re

from coopkit.runner import Scenario
from tests.test_strategy import GUEST

HISTORY_KB = 4300
# the host grows its campaign before it opens the server; the guest keeps trying to join meanwhile
GROWN_HOST = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}",
              "1|@waitconn", "1|@waitloaded 1"]


def test_bighistory_join(play):
    # a guest joins a campaign whose history is over 4 MB and gets all of it
    result = play(Scenario({
        "A": GROWN_HOST + ["3|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitfp 600", "1|@histinfo"],
    }, timeout=600))
    grown = re.findall(r"growhistory: history (\d+) KB", result.logs["A"])
    assert grown and int(grown[-1]) >= 4096, f"{result.outdir}: history not grown to 4 MB: {grown}"
    result.check({
        "A": ["mods match: sending the campaign history", "history transfer done:"],
        "B": ["entering Avenger as mirror"],
    })


def test_bighistory_restart(play):
    # The host grows the campaign, makes it a co-op one, saves and quits. The runner starts it again: it loads that
    # save and hosts again by itself (bAutoHostOnLoad). A guest that never held this campaign joins only then, so
    # the first send after the load is a whole history of over 4 MB.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", "1|@save",
              "1|@quit"],
        "B": GUEST + ["1|@waitfp 600", "1|@histinfo"],
    }, restart={
        "A": ["1|@port {port}", "2|@loadnewest", "1|@waitstrategy", "1|@waitguests 1", "3|@sendfp", "1|@histinfo"],
    }, start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")}, timeout=900))
    sent = [float(kb) for kb in re.findall(r"Wrote entire history to network queue: ([\d.]+) kb", result.logs["A"])]
    assert sent and sent[0] >= 4096, f"{result.outdir}: first send after the load not over 4 MB: {sent}"
    result.check({
        "A1": ["growhistory: history"],
        "A": ["host: co-op campaign loaded on the Avenger: hosting again", "mods match: sending the campaign history",
              "history transfer done:"],
        "B": ["entering Avenger as mirror"],
    }, match={"A1": [r"save done slot=\d+ ok=true"]}, also=result.reload_problems("A"))
