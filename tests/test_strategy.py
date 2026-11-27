"""Avenger (strategy layer) with two copies: A hosts a cheat-start campaign, B joins as guest 1.

Each scenario checks, besides its own expected lines: both copies finish, no forbidden line (desync, crash,
broken version chain, harness wait timeout), and equal campaign fingerprints at the end. The copies meet at
"@sendfp" / "@waitfp": the waiting copy goes on once its campaign fingerprint equals the sender's.
"""
from coopkit.runner import Scenario

# the host's "Host co-op" button makes the campaign a co-op one and opens the server; the host holds the baton
HOST = ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1"]
GUEST = ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy"]
# guests change the campaign through the baton (the strategy prototype's rules)
BATON_RULES = ["1|@hostrules 0"]


def test_baton_objects(play):
    # resources and new units both ways; the grant goes out right after a frame (command/merge race).
    # @walkback looks up the Avenger map item over the last 20 frames (the host crashed there before AlignHistory)
    play(Scenario({
        "A": BATON_RULES + HOST + ["1|GiveScientist", "0.01|@grant", "25|@batonreq", "1|@waitbaton", "1|@walkback 20",
                                   "1|GiveEngineer", "1|GiveResource Supplies 77", "1|@sendfp", "8|@crewinfo 4",
                                   "1|@verchain", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "0.01|GiveEngineer", "0.01|GiveResource AlienAlloy 9", "1|@waitfp",
                                    "1|@crewinfo 4", "1|@walkback 20", "1|@verchain", "1|@histinfo"],
    })).check({
        "A": ["baton granted epoch=1", "baton grant received epoch=2", "in sync", "walkback frames=20", "verchain objects="],
        "B": ["baton grant received epoch=1", "baton=mine", "baton granted epoch=2", "in sync", "walkback frames=20",
              "verchain objects="],
    })


def test_facility(play):
    # a facility is removed and built again; the guest swaps the room map both times
    play(Scenario({
        "A": HOST + ["2|@hud", "8|@clearroom 3", "10|@buildroom 3 Laboratory", "8|@rooms", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@hud", "1|@waitfp", "3|@rooms", "1|@histinfo"],
    })).check({
        "A": ["clearroom 3 removed facility", "buildroom 3 facility"],
        "B": ["room 3 swap AVG_Laboratory_A -> AVG_ER_A", "room 3 swap AVG_ER_A -> AVG_Laboratory_A", "in sync"],
    })


def test_blocked_without_baton(play):
    # the guest without the baton cannot create objects
    play(Scenario({
        "A": HOST + ["10|GiveEngineer", "1|@sendfp", "2|@crewinfo 3", "1|@histinfo"],
        "B": GUEST + ["2|GiveScientist", "1|@waitfp", "2|@crewinfo 3", "1|@histinfo"],
    })).check({
        "B": ["blocked frame without baton", "in sync"],
    })


def test_edit_gate(play):
    # A guest's request asks the holder (CoopBatonPrompt); a Yes while the holder has an edit screen (research)
    # open hands the baton over when that screen closes. Then B holds research while A, the host, asks: a host
    # request is not asked, it waits for B's edit screen. (The Geoscape is not an edit screen: CoopEditGate.)
    play(Scenario({
        # @closescreen: the game's debug red screens can sit on top of the stack, where @close would hit them
        "A": BATON_RULES + HOST + ["2|@open research", "5|@screens", "1|@waitprompt", "1|@batonanswer yes",
                                   "1|@waitgrantreq", "3|@hud", "1|@waitnobaton", "3|@open research", "5|@screens",
                                   "1|@waitbaton", "3|@closescreen UIChooseResearch", "1|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["8|@open research", "1|@waitbaton", "1|@waitgrantreq", "2|@screens",
                                    "3|@closescreen UIChooseResearch", "1|@waitfp", "1|@histinfo"],
    })).check({
        "A": ["baton prompt: player 1 asks for control", "baton prompt answered: hand it over",
              "last edit screen closed, handing over the requested baton",
              "edit screen UIChooseResearch opened without baton"],
        "B": ["edit screen UIChooseResearch opened without baton", "baton=mine", "baton request deferred: edit screen open",
              "last edit screen closed, handing over the requested baton"],
    })


def test_clock(play):
    # research finishes during a scan; the partner's clock follows, and after the handoff time goes on forward
    # on both (the fingerprints carry the hour)
    play(Scenario({
        "A": BATON_RULES + HOST + ["15|@close", "2|@research AlienBiotech", "1|@scan", "20|@pause", "1|@time", "3|@hud",
                                   "1|@waitprompt", "1|@batonanswer yes", "1|@waitfp", "1|@time", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["50|@time", "1|@ask", "3|@waitbaton", "1|@geoscape", "3|@scan", "5|@pause",
                                    "1|@time", "2|@hud", "1|@sendfp", "1|@time", "1|@histinfo"],
    })).check({
        "A": ["research started AlienBiotech", "clock set to t2035-3-"],
        "B": ["clock set to t2035-3-", "baton=mine"],
    })


def test_projects(play):
    # research and facility construction started by the host finish while the guest holds the baton and runs
    # the Geoscape; the guest clicks popups away (HQ projects do not complete while a UIAlert is open or the
    # Geoscape screen is closed). The guest's Geoscape loop is about 6-7 weeks of game time.
    geo_loop = ["1|@dismiss", "1|@geoscape", "2|@scan", "10|@time", "1|@screens"] * 12
    play(Scenario({
        "A": BATON_RULES + HOST + ["15|@close", "3|@hud", "3|@clearroom 3", "5|@construct 3 Laboratory", "3|@hud",
                                   "2|@research AlienBiotech", "2|@time", "1|@grant", "1|@waitfp 500", "1|@rooms",
                                   "1|@time", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "2|@time", "1|@geoscape"] + geo_loop
             + ["1|@pause", "1|@dismiss", "2|@hud", "5|@rooms", "1|@time", "1|@sendfp", "1|@histinfo"],
    }, timeout=600)).check({
        "A": ["construct 3 Laboratory started", "research started AlienBiotech",
              "room 3 swap AVG_ER_BuildState_A -> AVG_Laboratory_A", "projects=0 techs=21 facilities=19"],
        "B": ["baton=mine", "room 3 swap AVG_ER_A -> AVG_ER_BuildState_A", "projects=0 techs=21 facilities=19"],
    })


def test_rejoin(play):
    # the guest dies (process killed) while holding the baton and comes back; the host takes the baton back on
    # the closed connection, its change reaches the rejoined guest, and the baton goes to the rejoined guest
    play(Scenario({
        "A": BATON_RULES + HOST + ["5|GiveScientist", "1|@grant", "1|@histinfo", "1|@waitclosed 1", "2|@panel",
                                   "1|@waitjoins 2", "1|@waitloaded 2", "5|GiveResource Supplies 5", "5|@grant",
                                   "1|@waitfp", "1|@crewinfo 3", "1|@verchain", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "1|GiveEngineer", "5|@histinfo"],
    }, rejoin={
        "B": BATON_RULES + ["2|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitbaton",
                            "1|GiveResource AlienAlloy 3", "1|@sendfp", "3|@crewinfo 3", "1|@verchain", "1|@histinfo"],
    }, timeout=500)).check({
        "A": ["connection closed: the partner left; the host takes the baton back (had it: no)", "joins=2",
              "baton granted epoch=2", "in sync"],
        "B": ["baton grant received epoch=2", "baton=mine", "in sync", "crew 26 id="],
    })


def test_burst(play):
    # bursts of frames in one tick both ways (the network layer lost frames sent one by one)
    play(Scenario({
        "A": BATON_RULES + HOST + ["15|@close", "3|@hud", "5|@grant", "20|@batonreq", "1|@waitbaton", "3|@burst 10",
                                   "3|@burst 50", "1|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "3|@burst 10", "3|@burst 50", "1|@waitfp", "1|@histinfo"],
    })).check({
        "A": ["sent batch of 50 frames", "in sync"],
        "B": ["sent batch of 50 frames", "in sync"],
    })


def test_client_save(play):
    # the guest holding the baton saves while sending (this crashed it before guest saves were disabled,
    # CoopAutosaveMgr); the host still saves while sending
    play(Scenario({
        "A": BATON_RULES + HOST + ["15|@close", "3|@hud", "5|@grant", "25|@batonreq", "1|@waitbaton", "1|@autosave",
                                   "0.05|@burst 5", "3|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "5|@autosave", "0.05|@burst 5", "5|@autosave", "0.05|@burst 5",
                                    "5|@autosave", "1|@waitfp", "1|@histinfo"],
    })).check({
        "A": ["in sync"],
        "B": ["autosave skipped: co-op client", "sent batch", "in sync"],
    })


def test_client_save_menu(play):
    # manual saves on the guest: the pause menu's Save item is disabled and the save screen closes; the host's
    # pause menu keeps Save
    play(Scenario({
        "A": HOST + ["15|@close", "3|@hud", "3|@pausemenu", "2|@screens", "1|@close", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["10|@close", "3|@hud", "3|@pausemenu", "2|@screens", "1|@savescreen", "2|@screens", "1|@close",
                      "1|@waitfp", "1|@histinfo"],
    })).check({
        "A": ["screens UIPauseMenu"],
        "B": ["pause menu: save disabled on co-op client", "save screen closed: co-op client", "screens UIPauseMenu"],
    })


def test_panel_replies(play):
    # HUD panel button, the holder's prompt, Cancel in the wait dialog. A keeps research (an edit screen) open
    # from B's first request until well after B's Cancel and second ask, and says Yes meanwhile. Later B drops
    # the baton locally and asks again: with two players nobody holds it, so the host takes it and grants it.
    play(Scenario({
        "A": BATON_RULES + HOST + ["2|@open research", "1|@waitprompt", "10|@batonanswer yes", "25|@hud",
                                   "40|@histinfo"],
        "B": BATON_RULES + GUEST + ["8|@open research", "3|@cancelwait", "3|@ask", "15|@panel", "30|@nobaton",
                                    "1|@ask", "3|@panel", "5|@histinfo"],
    })).check({
        "A": ["baton prompt answered: hand it over", "baton request: nobody held it; the host takes it and grants it"],
        "B": ["waiting for baton cancelled, closing UIChooseResearch", "baton request: already sent",
              "baton request queued by partner", "baton=mine", "baton grant received epoch=2"],
    })
