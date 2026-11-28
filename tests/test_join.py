"""Joining a co-op campaign with two copies: A hosts, B joins as guest 1."""
import pytest

from coopkit.runner import Scenario
from tests.test_mission import LAUNCH
from tests.test_strategy import GUEST, HOST


def test_join(play):
    # the guest gets slot 1; the host compares mod lists (on by default) before it sends the campaign; the guest
    # enters the Avenger as mirror; chat goes both ways
    play(Scenario({
        "A": HOST + ["1|@say hello from the host", "3|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@say hello from player 2", "1|@waitfp", "1|@histinfo"],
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
        {"A": host + host_after, "B": GUEST[:1] + ["1|@waitrefused", "10|@netinfo"]},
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


def test_joinmismatch_mixed(play):
    # Two guests join together: B with the host's mods, C with an extra mod. C answers the host's mod list 60 s late
    # (@answerdelay), and B starts once C has its slot, so C's check still runs when B's campaign is due. Every
    # history reaches every connection: the host sends the campaign once C is refused and gone. C gets no history;
    # B gets the campaign once. Each guest asks for its own slot (@remember, three players): B's copy keeps slot 1
    # for test_join.
    result = play(Scenario({
        "A": HOST[:3] + ["0.01|@players 3", "1|@waitrefused", "1|@waitguests 1", "1|@sendfp", "1|@histinfo"],
        "B": ["1|@remember 127.0.0.1 {port} 1"] + GUEST + ["1|@waitfp", "1|@histinfo"],
        "C": ["1|@answerdelay 60", "1|@remember 127.0.0.1 {port} 2"] + GUEST[:1] + ["1|@waitrefused", "10|@netinfo"],
    }, start_after={"B": ("C", "the host gave us player slot")}, extra_mods={"C": [EXTRA_MOD]}, apart=("C",),
        timeout=900))
    refused_with_mod = rf"(?m)mods differ.*: +\+{EXTRA_MOD}\r?$"
    received = result.logs.get("B", "").count("event ReceiveHistory")
    result.check({
        "A": ["peer says lists match=true", "peer says lists match=false", "join refused, partner's mods differ",
              "refused: its slot is free again"],
        "B": ["the host gave us player slot 1", "match=true", "entering Avenger as mirror"],
        "C": ["the host refused the join: mods differ:", "guest: dropped the dead connection to the host"],
    }, forbid={
        "C": ["event ReceiveHistory", "entering Avenger"],
    }, match={"A": [refused_with_mod], "C": [refused_with_mod]},
        also=[] if received == 1 else [f"B: received {received} histories, not 1"])
