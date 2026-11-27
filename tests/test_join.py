"""Joining a co-op campaign with two copies: A hosts, B joins as guest 1."""
from coopkit.runner import Scenario
from tests.test_strategy import GUEST, HOST

# the host compares mod lists before it sends the campaign (bGateJoinOnMods)
MOD_GATE = ["1|@joingate 1"]


def test_join(play):
    # the guest gets slot 1, the mod lists match, the campaign arrives and the guest enters the Avenger as mirror;
    # chat goes both ways
    play(Scenario({
        "A": MOD_GATE + HOST + ["1|@say hello from the host", "3|@sendfp", "1|@histinfo"],
        "B": MOD_GATE + GUEST + ["1|@say hello from player 2", "1|@waitfp", "1|@histinfo"],
    })).check({
        "A": ["partner joined: player slot 1 (wanted 1)", "checking mods before sending the campaign",
              "peer says lists match=true", "mods match: sending the campaign history",
              "chat Player 2: hello from player 2"],
        "B": ["the host gave us player slot 1", "compare received=", "match=true", "entering Avenger as mirror",
              "chat Host: hello from the host", "in sync"],
    })
