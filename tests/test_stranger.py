"""Connections that never log in. Internet hosts reach a forwarded game port, and the host's engine accepts each one
as a connection (runs 20261127-195541-test_guestrestart, 20261129-200533-test_lategame_soak: 9 of them in 6 runs).
The runner's strangers (Scenario.strangers) are such connections: a UDP socket each, which sends a STUN binding
request and closes later."""
from coopkit.runner import Scenario
from tests.test_lategame import grown_host
from tests.test_mission import LAUNCH, SQUAD
from tests.test_strategy import GUEST, HOST

# A handoff's partial history grows with the campaign: 111 pieces in a new campaign (one batch, sent without the
# pacer), 950 with a 12 MB one (lategame_soak 2026-11-29). 8 MB makes it two batches, so the pacer runs the transfer.
GROWN_KB = 8192
# the host's handoff at the end of its first turn: its partial history is on the way to the guest
HANDOFF_SENT = "handoff: partial history sent"


def test_stranger_handoff(play):
    # Two strangers close while the host hands its first turn to the guest (lategame_soak 2026-11-29: a stranger's
    # close dropped the handoff's history transfer, and the guest never got its turn). The first connects as the
    # guest loads the mission map, more than the login limit before the handoff: the host has dropped it from the
    # network manager's list by then. The second connects as the host ends its turn: it is still waiting to log in.
    # Neither is a player: the guest gets its turn and the host gets its own back. The host's one "partner left" is
    # the close for the mission's build.
    result = play(Scenario({
        "A": grown_host(GROWN_KB) + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn",
                                                     "1|@netinfo", "2|@endturn", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600",
                      "1|@histinfo"],
    }, strangers=[("A", "guest has the mission history: telling it to load the map", HANDOFF_SENT),
                  ("A", "CoopExp: endturn result=", HANDOFF_SENT)], timeout=1200))
    left = result.logs["A"].count("the partner left")
    result.check({
        "A": ["host: connection closed while the mission is built", "never logged in within",
              "a connection that never logged in closed", "handoff: switch sent, watching player 1",
              "'S TURN (player 1)"],
        "B": ["turn banner: YOUR TURN (player 1)", "handoff: switch sent, watching player 0"],
    }, forbid={"A": ["history transfer dropped", "a connection closed: roll call"]},
        also=[] if left == 1 else [f"A: \"the partner left\" {left} times, not once"])


def test_login_after_block(play):
    # A guest reconnects right before the host's game blocks: the host's movie after the first mission blocks it for
    # 98 s, here a 19 s movie (@blockonaccept) does, inside the host's accept of the guest's connection, and the host's
    # co-op tick runs before the engine reads the login, as over Steam (run 20261130-090513-steamprobe_button: the host
    # dropped the guest as a stranger, and it stalled on its loading screen). The login limit counts the seconds the
    # host's game ran: the host keeps the connection, and the guest loads the Avenger again; both end with the same
    # campaign fingerprint (RunResult.problems). B leaves the Avenger only once it has told A "map loaded"
    # (@waitmaploaded): A's @waitloaded 1 counts it, and A arms the block after it.
    result = play(Scenario({
        "A": HOST + ["1|@blockonaccept CIN_TP_PostIntro", "1|@waitguests 0", "1|@waitloaded 2", "1|@sendfp",
                     "1|@histinfo"],
        # B connects again 5 s after its exit, once the host has counted its leave and armed the block
        "B": GUEST + ["1|@waitmaploaded", "2|@mainmenu", "5|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitfp",
                      "1|@histinfo"],
    }))
    result.check(forbid={"A": ["never logged in within"]},
                 match={"A": [r"blockonaccept: the game blocked (1[5-9]|[2-9]\d) s for CIN_TP_PostIntro; connections: "
                              r"0=''"]})
