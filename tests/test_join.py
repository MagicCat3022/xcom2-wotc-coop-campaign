"""Joining a co-op campaign with two copies: A hosts, B joins as guest 1."""
import pytest

from coopkit.runner import Scenario
from tests.test_mission import LAUNCH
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


# a mod the host lacks: the guest's mod list differs
EXTRA_MOD = "CoopDummyMod"


@pytest.mark.parametrize("where", ["avenger", "mission"])
def test_joinmismatch(play, where):
    # a guest with an extra mod is refused, on the Avenger and in a running mission: the host never treats it as
    # joined, sends it no history and plays on; the guest disconnects
    host = HOST[:3]
    start_after = {}
    if where == "avenger":
        host_after = ["1|@waitrefused", "1|@waitguests 0", "1|GiveEngineer", "1|@histinfo"]
    else:
        host += ["1|@squad 4", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH + ["1|@waitmyturn"]
        host_after = ["1|@waitrefused", "2|@endturn", "1|@waitmyturn", "1|@histinfo"]
        start_after = {"B": ("A", "turn banner: YOUR TURN (player 0)")}
    result = play(Scenario(
        {"A": MOD_GATE + host + host_after, "B": MOD_GATE + GUEST[:1] + ["1|@waitrefused", "10|@netinfo"]},
        start_after=start_after, extra_mods={"B": [EXTRA_MOD]}, apart=("B",), timeout=900))
    refused_with_mod = rf"(?m)mods differ.*: +\+{EXTRA_MOD}\r?$"
    result.check({
        "A": ["checking mods before sending the campaign", "peer says lists match=false",
              "join refused, partner's mods differ", "refused: its slot is free again"],
        "B": ["the host refused the join: mods differ:", "guest: dropped the dead connection to the host"],
    }, forbid={
        "A": ["mods match", "joined the running mission", "guests back", "history sent to guests"],
        "B": ["event ReceiveHistory", "entering Avenger"],
    }, match={"A": [refused_with_mod], "B": [refused_with_mod]})
