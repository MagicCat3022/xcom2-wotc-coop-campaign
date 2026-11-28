"""Missions with three players: A hosts, B is player 1, C is player 2, one soldier each.

Guests connect only to the host, so the host relays a guest's frames to every guest as a whole history and forwards a
switch from one guest to another once every guest has acknowledged those frames (CoopTacticalNet). A round runs host
group, player 1, player 2, aliens.
"""
from coopkit.runner import Scenario

# the host's campaign is grown first, so a relay of the mission's history takes several batches (CoopHistoryPacer)
RELAY_KB = 3000
MISSION = ["1|@squad 3", "1|@tagowners 0 1 2", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
           "2|@launch MissionSource_GuerillaOp", "1|@waittactical", "1|@markloaded", "1|@missionstart",
           "1|@waitmyturn", "1|@waitloadedsince 2"]
TAKEOVER = "player 2 has left: the host takes over initiative"
HANDOFF = "handoff: switch sent, watching player 1"


def guest(slot: int) -> list[str]:
    return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
            "1|@waittactical"]


def test_relay(play):
    # Mission 1: player 1 ends the mission on its turn. The host runs the end and relays nothing, so in mission 2
    # the host's first handoff completes (B's first @waitmyturn there times out when it does not).
    # Mission 2: player 1 ends its turn; the host relays its frames to both guests and holds its switch to player 2.
    # Player 2 quits while the relay arrives (its InGameData holds two batches) and stays offline. The host sends the
    # relay again to player 1 and, once player 1 has the frames, plays player 2's group itself (A's @waitmyturn
    # after its first handoff times out when it does not). The host's next handoff to player 1 completes, and
    # player 1's switch to player 2 goes back to the host.
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {RELAY_KB}", "1|@hostcoop {port}",
              "0.01|@players 3", "1|@waitguests 2", "1|@waitloaded 2", "1|@hud"] + MISSION
             + ["2|@endturn", "1|@waitpostmission", "1|@waitguests 2"] + MISSION
             + ["2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
                "1|@waitmyturn", "1|@histinfo"],
        "B": guest(1) + ["1|@waitmyturn", "2|EndBattle true", "1|@waitstrategy", "1|@waittactical",
                         "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo", "2|@endturn"],
        "C": guest(2) + ["1|@waitstrategy", "1|@waittactical", "1|@waitindata 1000", "0.01|@quit"],
    }, apart=("C",), timeout=2400))
    a = result.logs["A"]
    counts = {TAKEOVER: a.count(TAKEOVER), HANDOFF: a.count(HANDOFF)}
    result.check({
        "A": ["mission ended on player 1's turn: running its end here",
              "history transfer dropped: a connection closed",
              "host: the relay transfer was dropped: it goes out again to the guests still connected",
              "guest slot 2 disconnected; the host controls its soldiers"],
        "B": ["mission ended on this machine's turn: frames sent to the host",
              "guest: the host dropped the history it was sending: removed"],
    }, also=[] if counts == {TAKEOVER: 2, HANDOFF: 3}
       else [f"A: {counts[TAKEOVER]} takeovers of player 2's group (2 expected), {counts[HANDOFF]} handoffs to player 1 "
             f"(3 expected: mission 1, mission 2 rounds 1 and 2)"])
