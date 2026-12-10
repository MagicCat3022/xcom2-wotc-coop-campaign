"""Avenger (strategy layer) with two copies: A hosts a cheat-start campaign, B joins as guest 1 (and C as guest 2 in
test_guest_control).

Each scenario checks, besides its own expected lines: every copy finishes, no forbidden line (desync, crash,
broken version chain, harness wait timeout), and equal campaign fingerprints at the end. The copies meet at
"@sendfp" / "@waitfp": the waiting copy goes on once its campaign fingerprint equals the sender's.
"""
import re
from pathlib import Path

import pytest

from coopkit.runner import RunStopped, Scenario, line_problems

# per-player turns in the missions this host launches (@turnmode perplayer, CoopTactical.TurnMode). Shared turns are
# the default: a test written for per-player turns states them, and a shared-turn test adds "@turnmode shared" after
# HOST
PER_PLAYER = "0.01|@turnmode perplayer"
# the co-op screen's "Host co-op" (@hostcoop: CoopMenu.HostFromAvenger) makes the campaign a co-op one and opens the
# server; the host holds the baton. Per-player turns.
HOST = ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1", PER_PLAYER]
GUEST = ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy"]
# a player's way to host: the pause menu's Co-op item, then HOST CO-OP on the co-op screen, which closes both and opens
# the hosting dialog (set the port first: @port)
HOST_FROM_PAUSE = ["1|@pausemenu", "1|@pausepick Co-op", "1|@coopaction host"]
# guests change the campaign through the baton (the strategy prototype's rules)
BATON_RULES = ["1|@hostrules 0"]
POPUPS = re.compile(r"CoopSoak: popups queued=(\d+) units=(\S*) movies=(\S*)")
ALERT_CLICK = re.compile(r"CoopSoak: alerts click \S+ unit=(\d+)")
ALERT_ROUND = re.compile(r"CoopSoak: alerts clicked=(\d+) want=(\S+)")
# a saved campaign (coopkit.fixtures) that its host loads and hosts again by itself (tests/test_soak.py::test_fixture_join);
# per-player turns
FIXTURE_HOST = ["1|@port {port}", PER_PLAYER, "2|@loadfile {fixture}", "1|@waitstrategy", "1|@histinfo", "1|@waitguests 1"]
FIXTURE_START = dict(fixtures={"A": "soak4"},
                     start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")})
# CoopSession.Fingerprint: the XComHQ summary ends with the squad size; each wide part is ".name:hash" (CoopFingerprint)
FP_HQ = re.compile(r".*?\.squad\d+")
FP_SECTION = re.compile(r"\.([a-z]+):([0-9A-Fa-f]+)")
# a scenario that runs several in one campaign, one after the other: each copy logs this line between two parts, and
# each part's checks read only that part of the logs (split_parts)
NEXT_PART = "1|@mark next part"
PART_LINE = "CoopContent: mark next part"
# a screen lookup that found none: its time and the function that looked
SCREEN_LOOKUP = re.compile(r"^\[([\d.]+)\] ScriptWarning: Accessed None 'Screens'\s+\S+ \S+\s+Function (\S+)", re.M)
# the Avenger flies on the running clock of the player who started the flight
FLYING = r"waitarrive top=\S+ baton=true timescale=[1-9]\d* destination=\d+ avenger=flying"
AVENGER_AUTOSAVE = "Avenger autosave: a guest's changes merged since the last autosave"
# the guest's baton, its Control box, and the toast the grant shows once it set the baton (CoopSession.TryAcceptGrant);
# the logs of runs before v0.2.10 (the offline replays) say "control" where the game now says "command"
BOX_LINE = re.compile(r"^\[([\d.]+)\] (?:CoopCampaign: (baton=mine|control box: )"
                      r"|CoopRoster: toast: (You have (?:command|control)))", re.M)
# the holder the Control box names ("you" or a player's name, then the box's button, if any) and the player panel's rows
HOLDER_LINE = re.compile(r"^\[([\d.]+)\] (?:CoopCampaign: control box: (?:Command|Control): (.+?)(?: \[[^\]\r\n]*\])?"
                         r"|CoopHUD: co-op HUD rows: ([^\r\n]*))\r?$", re.M)
# a departure from a running Avenger (CoopDeparture.Hold) starts under what the player sees during the world's pause
# (CoopDeparture.Cover); with nothing on the screen over the Avenger, the game's loading movie starts for it
DEPARTURE_START = r"leaving the Avenger: the world pauses (?:under|over) [^\r\n]*? before {what}"
MOVIE_FOR_PAUSE = r"the game's loading movie \S+, started for the pause,"
# what this copy's screen shows in a frame (@coverwatch), and what covers the paused Avenger
COVER_FRAME = re.compile(r"\[([\d.]+)\] CoopCover: cover: ([^\r\n]+) on (\S+)")
PAUSE_COVERS = ("movie", "loading screen")
# the first frame after a departure's start (@coverwatch logs it when it differs from the frame before) comes within
# this many seconds; until then the frame logged before the start still shows
FIRST_FRAME_SECONDS = 0.25


def departure_paused(what: str, cover: str = MOVIE_FOR_PAUSE) -> list[str]:
    """The lines of a departure from a running Avenger (`what`, a pattern of the departure's name): it starts under
    `cover` (a pattern), and leaves once the world has been paused for 1 s or more by the wall clock (a pause that
    ended with its timer lasted 0.4 to 0.6 s after a long frame: run 20261207-173215-test_mission-fwsbv8aa). Without
    the pause the Wwise race crashed about 2 % of departures, too rarely for one run to show it, so the lines are the
    check."""
    return [rf"leaving the Avenger: the world pauses under {cover} before {what}(?=[\r\n])",
            rf"leaving the Avenger: paused [1-9]\d*\.\d s before {what}"]


def launch_paused(source: str) -> list[str]:
    """The host's launch of a mission of `source` in a co-op campaign waits for the world's pause under the launch's
    loading movie (the XCOM logo for a Skyranger flight) or its black screen, never over the Avenger, then leaves the
    Avenger (CoopStrategy). Unpaused, the Wwise race crashed 1 of 965 host launches (run hlmj3gtg)."""
    return departure_paused(rf"the launch of [^(\r\n]+ \({source}, map \S+\)",
                            r"(?:the loading movie \S+|the movie \S+|a black screen)")


def pause_cover_problems(key: str, text: str, what: str) -> list[str]:
    """Each departure `what` (a pattern) in this log, from its start to the next map's load: every frame @coverwatch
    logged shows a movie or the loading screen, so the player never sees the paused Avenger. @coverwatch logs a frame
    when it differs from the one before: the frame logged before the start shows until the first one after it."""
    found = []
    starts = list(re.finditer(r"\[([\d.]+)\] CoopDeparture: " + DEPARTURE_START.format(what=what), text))
    if not starts:
        return [f"{key}: no departure began: {what}"]
    for start in starts:
        load = text.find("Log: LoadMap: ", start.end())
        if load < 0:
            found.append(f"{key}: no map load after the departure at {start[1]}")
            continue
        before = list(COVER_FRAME.finditer(text, 0, start.start()))[-1:]
        during = list(COVER_FRAME.finditer(text, start.end(), load))
        if not during or float(during[0][1]) > float(start[1]) + FIRST_FRAME_SECONDS:
            during = before + during
        if not during:
            found.append(f"{key}: no frame watched (@coverwatch) during the departure at {start[1]}")
        found += [f"{key}: during the pause of the departure at {start[1]} the screen showed: {m[2]} on {m[3]}"
                  for m in during if m[2] not in PAUSE_COVERS]
    return found


def fp_parts(fp: str) -> tuple[str, dict[str, str]]:
    """A campaign fingerprint's XComHQ summary and its wide sections (name -> hash)."""
    hq = FP_HQ.match(fp).group(0)
    return hq, dict(FP_SECTION.findall(fp[len(hq):]))


def split_parts(logs: dict[str, str], count: int) -> list[dict[str, str]]:
    """Each copy's log cut at its part lines into the logs of `count` parts, in order; a part that a copy never
    reached is empty."""
    pieces = {key: text.split(PART_LINE, count - 1) for key, text in logs.items()}
    return [{key: split[n] if n < len(split) else "" for key, split in pieces.items()} for n in range(count)]


def shot_problems(tag: str, log: str, want: list[tuple[list[str], list[str]]]) -> list[str]:
    """Each @shot of a copy's process, in order, logs a line that matches each regular expression of its entry in want,
    and none of that entry's forbidden lines (plain text). A shot's lines run from its "shot taken" line to the next."""
    shots = log.split("CoopContent: shot taken")[1:]
    found = [] if len(shots) >= len(want) else [f"{tag}: {len(shots)} shots, not {len(want)}"]
    for n, (shot, (lines, forbidden)) in enumerate(zip(shots, want), 1):
        found += [f"{tag}: shot {n}: no line matches: {line}" for line in lines if not re.search(line, shot)]
        found += [f"{tag}: shot {n} shows: {line}" for line in forbidden if line in shot]
    return found


def box_problems(tag: str, text: str) -> list[str]:
    """Each "baton=mine" line of a copy is followed by its Control box's next "control box:" line before the toast "You
    have control", which the same grant logs once the baton is set: the box changes with the baton
    (CoopBatonPanel.RefreshAll), not at its next poll half a second later. The log time cannot tell the two apart: in
    the same call the box's line came 0.01 s after the baton's (run 20261206-023551-test_edit_gate-zrvh4o55)."""
    found, mine = [], None
    for m in BOX_LINE.finditer(text):
        if m[2] == "baton=mine":
            mine = m[1]
        elif mine is not None:
            if m[3]:
                found.append(f"{tag}: baton=mine at {mine}, the toast at {m[1]} came before the Control box changed")
            mine = None
    found += [] if mine is None else [f"{tag}: baton=mine at {mine}, the Control box did not change"]
    return found + ([] if "baton=mine" in text else [f"{tag}: no baton=mine line"])


def rows_give(rows: str, holder: str) -> bool:
    """Whether a "co-op HUD rows:" line's row with "has control" is `holder` as the Control box names them: "you" (the
    row marked "(you)") or the name after the row's tag ("HOST Ann connected has control - Looking around")."""
    for row in rows.split(" | "):
        head = row.split(" - ", 1)[0]
        if head.endswith(" has control"):
            return " (you) " in head if holder == "you" else head.split(" ", 1)[1].startswith(holder + " ")
    return False


def rows_problems(tag: str, text: str) -> list[str]:
    """Each time a copy's Control box names a new holder ("control box: Control: Bob"), the player panel's next
    "co-op HUD rows:" line that gives that holder control comes at the same log time: the rows change with the box
    (CoopHUDScreen.ControlChanged), not at the panel's next poll half a second later."""
    found, holder, change, changes = [], None, None, 0
    for m in HOLDER_LINE.finditer(text):
        if m[2] is not None:
            if change is not None:
                found.append(f"{tag}: the Control box named {change[1]} at {change[0]}, the player panel did not")
                change = None
            if holder is not None and m[2] != holder:
                change = (m[1], m[2])
                changes += 1
            holder = m[2]
        elif change is not None and rows_give(m[3], change[1]):
            if m[1] != change[0]:
                found.append(f"{tag}: the Control box named {change[1]} at {change[0]}, the player panel at {m[1]}")
            change = None
    if change is not None:
        found.append(f"{tag}: the Control box named {change[1]} at {change[0]}, the player panel did not")
    return found + ([] if changes else [f"{tag}: the Control box named no new holder"])


def comes_before(tag: str, text: str, first: str, then: str) -> list[str]:
    """The copy's log has the line `first` and, after its first occurrence, the line `then`."""
    start = text.find(first)
    return [] if start >= 0 and text.find(then, start) >= 0 else [f'{tag}: no "{then}" after "{first}"']


def test_baton_objects(play):
    # Resources and new units both ways, the grant right after a frame (command/merge race), bursts and autosaves: one
    # baton scenario that carries the checks of the former test_blocked_without_baton, test_burst and test_client_save:
    # 1. (test_blocked_without_baton) B has no baton and creates a unit: "blocked frame without baton". A's own new unit
    #    reaches B: B's "in sync" comes before the grant, and A's and B's first @histinfo fingerprints are equal.
    # 2. (test_baton_objects) A grants right after a frame ("baton granted epoch=1" on A; "baton grant received
    #    epoch=1" and "baton=mine" on B). B creates a unit and gives resources, then A takes the baton back ("baton
    #    granted epoch=2" on B, "baton grant received epoch=2" on A) and does the same; "in sync" on both.
    #    @walkback looks up the Avenger map item over the last 20 frames (the host crashed there before AlignHistory)
    #    and @verchain finds no broken version chain, on both.
    # 3. (test_burst) bursts of frames in one tick both ways (the network layer lost frames sent one by one): "sent
    #    batch of 50 frames" on B while it holds the baton and on A after the take-back, "in sync" on both.
    # 4. (test_client_save) the guest holding the baton saves while sending (this crashed it before guest saves were
    #    disabled, CoopAutosaveMgr): "autosave skipped: co-op client" and "sent batch" on B; the host still saves
    #    while sending after the take-back.
    # B signals after its first @histinfo, so A's next unit comes after both first fingerprints, and when its last
    # autosave is done, and A takes the baton back after that. @waitsent before each burst keeps the burst's frames in
    # a batch of their own.
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens",
                                   "1|@closescreen UIAlert", "2|@hud", "3|GiveEngineer", "1|@sendfp", "1|@crewinfo 3",
                                   "1|@histinfo", "1|@waitsignal 120", "1|GiveScientist", "0.01|@grant",
                                   "1|@waitsignal 120", "1|@batonreq", "1|@waitbaton", "1|@walkback 20", "1|GiveEngineer",
                                   "1|GiveResource Supplies 77", "1|@waitsent", "1|@burst 10", "1|@waitsent",
                                   "1|@burst 50", "1|@autosave", "0.05|@burst 5", "1|@sendfp", "1|@crewinfo 4",
                                   "1|@verchain", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["2|GiveScientist", "1|@waitfp", "1|@crewinfo 3", "1|@histinfo", "1|@signal",
                                    "1|@waitbaton", "0.01|GiveEngineer", "0.01|GiveResource AlienAlloy 9", "1|@waitsent",
                                    "1|@burst 10", "1|@waitsent", "1|@burst 50", "1|@waitsent", "1|@autosave",
                                    "0.05|@burst 5", "1|@waitsent", "1|@autosave", "0.05|@burst 5", "1|@waitsent",
                                    "1|@autosave", "1|@signal", "1|@waitfp", "1|@crewinfo 4", "1|@walkback 20",
                                    "1|@verchain", "1|@histinfo"],
    }))
    a, b = result.logs["A"], result.logs["B"]
    hists = {tag: [e["fp"] for e in result.events(tag, "hist")] for tag in "AB"}
    also = [] if hists["A"][:1] and hists["A"][:1] == hists["B"][:1] else [
        f"the fingerprints after A's first unit differ: A {hists['A'][:1]}, B {hists['B'][:1]}"]
    also += comes_before("B", b, "in sync", "baton grant received epoch=1")
    also += comes_before("B", b, "autosave skipped: co-op client", "baton granted epoch=2")
    also += comes_before("B", b, "sent batch of 50 frames", "baton granted epoch=2")
    also += comes_before("A", a, "in sync", "baton grant received epoch=2")
    also += comes_before("A", a, "baton grant received epoch=2", "sent batch of 50 frames")
    result.check({
        "A": ["baton granted epoch=1", "baton grant received epoch=2", "in sync", "walkback frames=20",
              "verchain objects=", "sent batch of 50 frames"],
        "B": ["baton grant received epoch=1", "baton=mine", "baton granted epoch=2", "in sync", "walkback frames=20",
              "verchain objects=", "blocked frame without baton", "sent batch of 50 frames",
              "autosave skipped: co-op client", "sent batch"],
    }, also=also)


def test_facility(play):
    # a facility is removed and built again; the guest swaps the room map both times
    play(Scenario({
        # the removal and the build each swap the room's map on both copies for seconds; no step waits for a swap
        "A": HOST + ["2|@hud", "8|@clearroom 3", "10|@buildroom 3 Laboratory", "8|@rooms", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@hud", "1|@waitfp", "3|@rooms", "1|@histinfo"],
    })).check({
        "A": ["clearroom 3 removed facility", "buildroom 3 facility"],
        "B": ["room 3 swap AVG_Laboratory_A -> AVG_ER_A", "room 3 swap AVG_ER_A -> AVG_Laboratory_A", "in sync"],
    })


def test_edit_gate(play):
    # Two parts in one campaign (split_parts), the second from the host holding the baton again with no screen open.
    # 1. A guest's request asks the holder (CoopBatonPrompt); a Yes while the holder has an edit screen (research)
    #    open hands the baton over when that screen closes. Then B holds research while A, the host, asks: a host
    #    request is not asked, it waits for B's edit screen. (The Geoscape is not an edit screen: CoopEditGate.)
    # 2. (the former test_panel_replies) HUD panel button, the holder's prompt, Cancel in the wait dialog. A keeps
    #    research (an edit screen) open from B's first request until B's Cancel and second ask are done, and says Yes
    #    meanwhile; the signals tell each copy when the other is ready. A closes research when B has logged its panel.
    #    Then B drops the baton locally and asks again: with two players nobody holds it, so the host takes it and
    #    grants it. Each time B gets the baton, its Control box says so at once (box_problems).
    # A and B signal each other when the other may go on: A when its research is open (B asks) and, in part 2, when B
    # may cancel and when it answered; B when it holds the baton (A takes it), after its ask and after its panel.
    result = play(Scenario({
        # @closescreen: the game's debug red screens can sit on top of the stack, where @close would hit them
        "A": BATON_RULES + HOST + ["1|@open research", "1|@waitscreen UIChooseResearch", "1|@signal", "1|@screens",
                                   "1|@waitprompt", "1|@batonanswer yes", "1|@waitgrantreq", "1|@hud", "1|@waitnobaton",
                                   "1|@waitsignal 120", "1|@open research", "1|@waitscreen UIChooseResearch",
                                   "1|@screens", "1|@waitbaton", "1|@closescreen UIChooseResearch", "1|@sendfp",
                                   "1|@histinfo",
                                   NEXT_PART,
                                   "2|@open research", "1|@signal", "1|@waitprompt", "1|@waitsignal 120",
                                   "1|@batonanswer yes", "1|@signal", "1|@waitsignal 120", "1|@hud", "1|@waitfp",
                                   "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitsignal 120", "1|@open research", "1|@waitbaton", "1|@signal",
                                    "1|@waitgrantreq", "1|@screens", "1|@closescreen UIChooseResearch", "1|@waitfp",
                                    "1|@histinfo",
                                    NEXT_PART,
                                    "1|@waitsignal 120", "1|@open research", "1|@waitscreen UIProgressDialogue",
                                    "1|@cancelwait", "1|@ask", "1|@signal", "1|@waitsignal 120", "1|@panel",
                                    "1|@signal", "1|@waitbaton", "1|@nobaton", "1|@ask", "1|@waitbaton", "1|@panel",
                                    "1|@sendfp", "1|@histinfo"],
    }))
    first, second = split_parts(result.logs, 2)
    also = [f"part 1: {p}" for p in line_problems(first, {
        "A": ["baton prompt: player 1 asks for control", "baton prompt answered: hand it over",
              "last edit screen closed, handing over the requested baton",
              "edit screen UIChooseResearch opened without baton"],
        "B": ["edit screen UIChooseResearch opened without baton", "baton=mine", "baton request deferred: edit screen open",
              "last edit screen closed, handing over the requested baton"],
    })]
    also += [f"part 2: {p}" for p in line_problems(second, {
        "A": ["baton prompt answered: hand it over", "baton request: nobody held it; the host takes it and grants it"],
        "B": ["waiting for baton cancelled, closing UIChooseResearch", "baton request: already sent",
              "baton request queued by partner", "baton=mine"],
    })]
    # B gets the baton twice in this part: from the host's Yes once its research closed, then from the host's take
    grants = re.findall(r"baton grant received epoch=(\d+)", second["B"])
    also += [] if len(grants) == 2 and int(grants[1]) == int(grants[0]) + 1 else [
        f"part 2: B's baton grants are epochs {grants}, not two in a row"]
    also += [f"part 2: {p}" for p in box_problems("B", second["B"])]
    result.check(also=also)


# @time: the history's clock, then the Geoscape's, the clock this copy shows and runs (year, month, day, seconds)
CLOCKS = re.compile(r"CoopHarness: time history=(\d+)-(\d+)-(\d+)\+(\d+)s rules=\S+ geoscape=(\d+)-(\d+)-(\d+)\+(\d+)s")


def clock_back_problems(tag: str, log: str, lines: int) -> list[str]:
    """At least `lines` @time lines of the copy, and at each one the history's and the Geoscape's clock are no
    earlier than at the line before."""
    times = [(tuple(map(int, m.groups()[:4])), tuple(map(int, m.groups()[4:]))) for m in CLOCKS.finditer(log)]
    print(f"{tag} clocks (history, geoscape): {times}")
    found = [] if len(times) >= lines else [f"{tag}: {len(times)} @time lines, not {lines}"]
    for (history, geo), (next_history, next_geo) in zip(times, times[1:]):
        if next_history < history:
            found.append(f"{tag}: the history's clock went back from {history} to {next_history}")
        if next_geo < geo:
            found.append(f"{tag}: the Geoscape's clock went back from {geo} to {next_geo}")
    return found


def test_watch_clock(play):
    # A watcher's clock once the holder's Geoscape is closed. The guest gets control, scans on its Geoscape while the
    # host watches it (the guest sends its clock, "CoopGeoTime"), goes back to the Avenger and gives control back. The
    # host scans days on. The guest asks for control again from the Avenger and gets it, while the host stays on its
    # Geoscape and watches; the guest's Geoscape stays closed. Then the guest gives control back, and the host's
    # Geoscape pauses, which writes its clock into the history. On both copies neither clock ever goes back.
    # The former test_clock is carried: the host starts research (AlienBiotech) before the first scan, so a research
    # project runs through the scans. "research started AlienBiotech" on A; "clock set to t2035-3-" on A and on B (a
    # merge of the partner's Geoscape pause copies its clock into this copy's memory clock, and the clocks go on
    # forward from the handoff: the @time lines); "baton=mine" on B (the guest took control).
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens",
                                   "1|@closescreen UIAlert", "1|@geoscape", "2|@dismiss", "1|@research AlienBiotech",
                                   "1|@time", "1|@sendfp", "1|@waitprompt",
                                   "1|@batonanswer yes", "1|@waitnobaton", "2|@time", "1|@waitbaton", "2|@time",
                                   # the scan runs 6 s of real time: the days it scans move the clocks the test reads
                                   "1|@scan", "6|@pause", "2|@dismiss", "1|@time", "1|@sendfp", "1|@waitprompt",
                                   "1|@batonanswer yes", "1|@waitnobaton", "2|@time", "2|@time", "1|@waitbaton",
                                   "2|@time", "1|@pause", "1|@time", "1|@sendfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitfp 300", "1|@time", "1|@ask", "1|@waitbaton", "1|@geoscape", "2|@scan",
                                    "4|@pause", "1|@time", "1|@dismiss", "1|@hud", "1|@grant", "1|@waitnobaton",
                                    "1|@waitfp 300", "1|@time", "1|@ask", "1|@waitbaton", "2|@time", "4|@grant",
                                    "1|@waitnobaton", "1|@waitfp 300", "1|@time", "1|@histinfo"],
    }, timeout=900))
    result.check({
        "A": ["geoscape: host clock received", "geoscape: watching the Geoscape of the player in control",
              "baton prompt answered: hand it over", "research started AlienBiotech", "clock set to t2035-3-"],
        "B": ["baton=mine", "clock set to t2035-3-"],
    }, also=clock_back_problems("A", result.logs.get("A", ""), 8)
        + clock_back_problems("B", result.logs.get("B", ""), 5))


def test_avenger_autosave(play):
    # The guest takes the baton and gives the campaign an engineer. The host closes the campaign's opening alerts first,
    # before the guest asks: an open edit screen holds the baton back. The host signals after its last alert close and
    # the guest waits for the signal. The opening can stack two UIAlerts or put a debug red screen over one, where
    # @close would hit the red screen, so the host closes UIAlert by class twice. The base game autosaves on the
    # Avenger only on a switch to or from the Geoscape and after a mission, so the host autosaves once a guest's batch
    # has merged: when the guest's frames have stopped for 5 s and nothing is being sent, joined, edited or launched,
    # at most once per AvengerAutosaveSeconds (60 s). The host stays on the Avenger past that limit.
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens",
                                   "1|@closescreen UIAlert", "1|@signal", "2|@screens", "1|@waitprompt",
                                   # the host stays on the Avenger past AvengerAutosaveSeconds (60 s), the limit checked
                                   "1|@batonanswer yes", "1|@waitfp", "70|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitsignal 120", "1|@ask", "1|@waitbaton", "1|GiveEngineer", "1|@sendfp",
                                    "1|@histinfo"],
    }))
    a = result.logs["A"]
    merged = a.find("received merge state")
    saved = a.find(AVENGER_AUTOSAVE, merged) if merged >= 0 else -1
    also = [] if saved >= 0 and "save finished ok=true" in a[saved:] else [
        f"A: no finished autosave after the guest's merge (merge at {merged}, autosave at {saved})"]
    result.check({"A": [AVENGER_AUTOSAVE, "autosave requested ironman=false tactical=false client=false"]}, also=also)


def test_queued_popups(play):
    # A popup the game cannot show at once waits in XComHQ.QueuedDynamicPopups with a callback bound to the objects
    # of the machine that queued it; a merged copy shown and clicked on the partner stops the partner's game
    # ("Failed to find function NewStaffAvailableCB in UIAlert"). Both ways: the holder gets three faction soldiers
    # (new-soldier alerts with a callback) while its research screen is open; the partner sits on the Avenger and
    # must show none. The holder clicks all of its own once the screen closes, then B holds the baton and does the
    # same. "@popups" logs the queue with each alert's unit.
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@waitscreen UIAlert 60", "1|@dismiss", "2|@hud", "2|@open research",
                                   "2|@screens", "1|GiveFactionSoldiers",
                                   # research stays open 25 s while the partner gets the queued popups' merges and must
                                   # show none of them: the check is that nothing shows in that time
                                   "2|@popups", "1|@sendfp", "25|@closescreen UIChooseResearch", "1|@alerts all 180",
                                   "2|@popups", "1|@grant", "1|@waitfp 300", "1|@alerts 0 15", "1|@popups",
                                   "1|@waitfp 300", "1|@popups", "1|@histinfo"],
        # the guest's start alerts come at no fixed time after its Avenger loads, or not at all: no state to wait for
        "B": BATON_RULES + GUEST + ["10|@dismiss", "2|@hud", "1|@screens", "1|@waitfp 300", "1|@screens",
                                    "1|@alerts 0 15", "1|@popups", "1|@waitbaton", "2|@dismiss", "1|@hud",
                                    "2|@open research", "2|@screens", "1|GiveFactionSoldiers", "2|@popups", "1|@sendfp",
                                    # research stays open 25 s while the partner must show none of the popups
                                    "25|@closescreen UIChooseResearch", "1|@alerts all 180", "2|@popups", "1|@sendfp",
                                    "1|@histinfo"],
    }, timeout=600))
    also = []
    queues = {tag: POPUPS.findall(result.logs[tag]) for tag in "AB"}
    # A's own alerts come first (its first @popups lists them), B's second
    for tag, own_first in (("A", True), ("B", False)):
        units = queues[tag][0 if own_first else 1][1] if len(queues[tag]) > 1 else ""
        if not units:
            also.append(f"{tag}: no alerts queued after its GiveFactionSoldiers: {queues[tag]}")
            continue
        own = units.split(",")
        rounds = ALERT_ROUND.findall(result.logs[tag])
        wanted = [(str(len(own)), "all"), ("0", "0")]
        if not own_first:
            wanted.reverse()
        if rounds != wanted:
            also.append(f"{tag}: alert rounds {rounds}, not {wanted}")
        # every alert this copy queued is clicked here, once, and the partner's none
        clicked = ALERT_CLICK.findall(result.logs[tag])
        if sorted(clicked) != sorted(own):
            also.append(f"{tag}: clicked alerts of units {clicked}, queued {own}")
    last = {tag: queues[tag][-1:] for tag in "AB"}
    if last["A"] != last["B"] or not last["A"] or last["A"][0][0] != "0":
        also.append(f"last queues differ or one is left: {last}")
    result.check({
        "A": ["baton granted epoch=1"],
        "B": ["baton=mine"],
    }, match={
        "A": [r"queued popups: kept 0 own, dropped [1-9]\d* from the partner"],
        "B": [r"queued popups: kept 0 own, dropped [1-9]\d* from the partner"],
    }, also=also)


def test_rejoin(play):
    # the guest dies (process killed) while holding the baton and comes back; the host takes the baton back on
    # the closed connection, its change reaches the rejoined guest, and the baton goes to the rejoined guest
    play(Scenario({
        # the 5 s pauses let a change's batch reach the other copy before the next event (the grant, the kill at B's
        # last step); no step waits for a batch's arrival
        "A": BATON_RULES + HOST + ["5|GiveScientist", "1|@grant", "1|@histinfo", "1|@waitclosed 1", "2|@panel",
                                   # the rejoined guest takes merges only some seconds after its "map loaded"
                                   "1|@waitjoins 2", "1|@waitloaded 2", "5|GiveResource Supplies 5", "5|@grant",
                                   "1|@waitfp", "1|@crewinfo 3", "1|@verchain", "1|@histinfo"],
        # B's engineer reaches the host before the runner kills B at its last step
        "B": BATON_RULES + GUEST + ["1|@waitbaton", "1|GiveEngineer", "5|@histinfo"],
    }, rejoin={
        "B": BATON_RULES + ["2|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@waitbaton",
                            "1|GiveResource AlienAlloy 3", "1|@sendfp", "3|@crewinfo 3", "1|@verchain", "1|@histinfo"],
    }, timeout=500)).check({
        "A": ["connection closed: the partner left; the host takes the baton back (had it: no)", "joins=2",
              "baton granted epoch=2", "in sync"],
        "B": ["baton grant received epoch=2", "baton=mine", "in sync", "crew 26 id="],
    })


PAUSE_ITEMS = ("Save Game", "Load Game", "Change Difficulty")
DIFFICULTY = re.compile(r"CoopExp: difficulty now=(\d+)")
DIFFICULTY_FRAME = "local frame without baton: CC Changing User-Selected Difficulty"


def test_client_save_menu(play):
    # The guest's pause menu greys out Save, Load Game and Change Difficulty (@shot), and a save, load or difficulty
    # screen that the menu opens anyway closes at once. The host's pause menu keeps all three. A difficulty change the
    # guest makes anyway (@difficulty 3: the frame Change Difficulty submits) stays on its machine; the host's next
    # batch shows it in the fingerprint's settings part, and the resync gives the guest the host's difficulty back.
    result = play(Scenario({
        "A": HOST + ["1|@waitscreen UIAlert 60", "1|@close", "3|@hud", "3|@pausemenu", "2|@screens", "1|@shot",
                     "1|@close", "1|@sendfp",
                     # the host's next batch comes after the guest's @difficulty 3, which follows the guest's menu
                     # steps; nothing tells the host that the change is made
                     "30|GiveResource Supplies 10", "1|@waitresync 1", "1|@sendfp", "1|@difficulty", "1|@histinfo"],
        # the guest's start alert comes at no fixed time after its join, or not at all
        "B": GUEST + ["10|@close", "3|@hud", "3|@pausemenu", "2|@screens", "1|@shot", "1|@savescreen", "2|@screens",
                      "1|@pausepick Load Game", "2|@screens", "1|@pausepick Change Difficulty", "2|@screens",
                      "1|@close", "1|@waitfp", "1|@difficulty 3", "1|@waitfp", "1|@difficulty", "1|@histinfo"],
    }, desync=("B",)))
    print(f"screenshots: {result.shots}")
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    greyed = [f"shot: drawn DisabledItem on UIPauseMenu: {item}" for item in PAUSE_ITEMS]
    levels = {"A": DIFFICULTY.findall(a)[-1:], "B": DIFFICULTY.findall(b)[-1:]}
    also = shot_problems("A", a, [(["shot: shown UIPauseMenu"], greyed)])
    also += shot_problems("B", b, [([re.escape(line) for line in greyed], [])])
    also += [] if levels["A"] and levels["A"] == levels["B"] else [f"difficulty: host {levels['A']}, guest {levels['B']}"]
    # only @difficulty 3 changes the guest's difficulty: the pause menu's screen closed before it could
    also += [] if b.count(DIFFICULTY_FRAME) == 1 else [f"B: {b.count(DIFFICULTY_FRAME)} difficulty frames, not 1"]
    desync = re.search(r"DESYNC remote=(\S+) local=(\S+)", b)
    if desync:
        remote, local = (fp_parts(fp)[1] for fp in desync.groups())
        also += [] if remote.get("set") != local.get("set") else [f"B: same settings part at the DESYNC: {remote}"]
        also += [f"B: {name} part differs at the DESYNC" for name in remote if name != "set" and remote[name] != local.get(name)]
    result.check({
        "A": ["screens UIPauseMenu", "resync request from player 1: fingerprint differs after a batch"],
        "B": ["pause menu: save disabled on co-op client", "pause menu: load and difficulty disabled on co-op client",
              "save screen closed: co-op client", "screens UIPauseMenu",
              "UILoadGame closed: co-op client (the pause menu opened it)",
              "UIShellDifficulty closed: co-op client (the pause menu opened it)", "difficulty set=3 now=3",
              "DESYNC remote=", "resync done: in sync"],
    }, also=also)


# three copies with the guest rules: A hosts for two guests and holds control, B joins as player 2 (slot 1) and C as
# player 3 (slot 2)
HOST_OF_TWO = BATON_RULES + ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", PER_PLAYER, "0.01|@players 3",
                             # the start alerts come at no fixed time after the joins, or not at all
                             "1|@waitguests 2", "5|@screens", "1|@closescreen UIAlert", "2|@screens",
                             "1|@closescreen UIAlert", "2|@screens", "1|@hud", "1|@sendfp"]

# test_guest_control, part 2: the host's take while player 2 holds control. Player 1, without control, answers the
# request too, and its answer and player 2's grant reach the host in either order (each comes 0.01 s after the request)
TAKE_GRANT = "baton grant received epoch=3"
TAKE_ANSWER_FIRST = "baton request answered by player 1 without control; player 2 has it"
TAKE_ANSWER_LATE = "baton request answered: partner does not hold it"
HOST_TAKES = "baton: nobody held it; the host takes it"


def take_answer_problems(tag: str, text: str) -> list[str]:
    """The host's take of test_guest_control's part 2: player 1's answer, read before player 2's grant, leaves control
    with player 2 (TAKE_ANSWER_FIRST); read after it, it finds the host holding control (TAKE_ANSWER_LATE after
    TAKE_GRANT). The host never takes control on player 1's word (run 20261206-020509-test_guest_control-riabsp79: the
    grant came first)."""
    grant = text.find(TAKE_GRANT)
    first = text.find(TAKE_ANSWER_FIRST)
    found = [] if grant >= 0 and (0 <= first < grant or text.find(TAKE_ANSWER_LATE, grant) >= 0) else [
        f'{tag}: no "{TAKE_ANSWER_FIRST}" before "{TAKE_GRANT}", nor "{TAKE_ANSWER_LATE}" after it']
    return found + ([f"{tag}: {HOST_TAKES}"] if HOST_TAKES in text else [])


def guest(slot: int) -> list[str]:
    return BATON_RULES + [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
                          "1|@waitfp"]


def test_guest_control(play):
    # Three players pass control around (split_parts):
    # 1. B asks the host for control. C asks while the host's prompt is still up: C's toast says to ask again, and C
    #    takes no part in the grant to B. B starts research and gets supplies.
    # 2. C asks while B holds control: the host passes the request on, B says yes, and the host passes B's grant on
    #    with B's changes, which reached only the host. C gets supplies; the host takes control back, which brings C's
    #    changes to B; B's answer to the take does not make the host take control (take_answer_problems).
    # 3. (the former test_guest_control_promised, from the host holding control again) B asks and gets control, and
    #    holds research open (an edit screen). C asks and B says yes: control is promised to C once B closes the screen.
    #    The host then takes control: its take goes first, C's toast says to ask again and C's Ask button comes back,
    #    and B's closing hands control to the host. C never holds control in this part.
    # The host's signals reach both guests and only C waits for them: C asks once the host's prompt for B is up, C
    # takes its panel and starts part 2 once part 1's last fingerprint is sent, and C asks in part 3 once B holds
    # research open. A guest's signal reaches only the host: C's once its toast shows (the host has its request), B's
    # once its research is open and once C's request waits for it.
    result = play(Scenario({
        "A": HOST_OF_TWO + ["1|@waitprompt", "1|@signal", "1|@waitsignal 120", "1|@batonanswer yes", "1|@waitfp 180",
                            "1|@sendfp", "1|@signal", NEXT_PART,
                            "1|@waitfp 300", "1|@batonreq", "1|@waitbaton", "1|@sendfp", "1|@histinfo", NEXT_PART,
                            "1|@waitprompt", "2|@batonanswer yes", "1|@waitsignal 120", "1|@signal",
                            "1|@waitsignal 120", "1|@batonreq", "1|@waitbaton", "2|@sendfp", "1|@histinfo"],
        "B": guest(1) + ["2|@ask", "1|@waitbaton", "1|@research AlienBiotech", "1|GiveResource Supplies 7",
                         "3|@sendfp", "1|@waitfp", NEXT_PART,
                         "1|@waitprompt", "1|@batonanswer yes", "1|@waitfp 300", "1|@histinfo", NEXT_PART,
                         "2|@ask", "1|@waitbaton", "1|@open research", "1|@waitscreen UIChooseResearch", "1|@screens",
                         "1|@signal", "1|@waitprompt", "2|@batonanswer yes", "1|@waitgrantreq", "1|@signal",
                         "1|@waittoast takes command when you close", "1|@closescreen UIChooseResearch", "1|@waitfp",
                         "1|@histinfo"],
        "C": guest(2) + ["1|@waitsignal 120", "1|@ask", "1|@waittoast is answering", "0.5|@shot", "1|@signal",
                         "1|@waitsignal 120", "1|@panel", NEXT_PART,
                         "1|@ask", "1|@waitbaton", "1|@waitfp 60", "1|@time", "1|GiveResource Supplies 3", "2|@sendfp",
                         "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo", NEXT_PART,
                         "1|@waitsignal 120", "1|@ask", "1|@waittoast is answering", "0.5|@shot", "2|@panel",
                         "1|@waitfp", "1|@histinfo"],
    }, timeout=1200))
    first, second, third = split_parts(result.logs, 3)
    also = [f"part 1: {p}" for p in line_problems(first, {
        "A": ["baton prompt: player 1 asks for control",
              "baton prompt: already asking player 1; player 2 is told to ask again"],
        "B": ["baton grant received epoch=1", "baton=mine"],
        "C": ["baton request: the holder answers player 1's request first", "baton grant epoch=1 to player 1: not ours"],
    }, forbid={"C": ["baton=mine", "baton grant received"]}, match={
        "A": [r"baton granted epoch=1 .* to player 1"],
        "C": [r'panel visible=true label="[^"]*" button=true "Ask for command"'],
    })]
    also += shot_problems("C", first["C"], [([r"shot: drawn EventNotice on UIEventNotices: .*[Ii]s answering"], [])])
    also += [f"part 2: {p}" for p in line_problems(second, {
        "A": ["baton request of player 2 passed on to player 1", "baton grant epoch=2 to player 2 passed on",
              TAKE_GRANT],
        "B": ["baton prompt: player 2 asks for control", "baton grant epoch=2 to player 2: not ours",
              "baton request ignored: not mine", "in sync"],
        "C": ["baton grant received epoch=2", "baton=mine", "in sync", "baton=partner"],
    }, match={"B": [r"baton granted epoch=2 .* to player 2"],
              "C": [r"Research#\d+=AlienBiotech,done@", r"baton granted epoch=3 .* to player 0"]})]
    # B's batches go on when B hands over to C, C's when C hands back to the host
    relays = second["A"].count("objects of a guest's batches to the guests")
    also += [] if relays == 2 else [f"A: guests' batches relayed {relays} times, not 2"]
    also += [f"part 2: {p}" for p in take_answer_problems("A", second["A"])]
    # the grants of parts 1 and 2 are epochs 1 to 3: B asks again (epoch 4) and hands control to the host (epoch 5)
    also += [f"part 3: {p}" for p in line_problems(third, {
        "A": ["baton request queued by partner", "baton grant received epoch=5"],
        "B": ["baton prompt: player 2 asks for control", "baton prompt answered: hand it over",
              "baton request of player 2 waits no more: player 0's goes first", "baton request deferred: edit screen open",
              "last edit screen closed, handing over the requested baton"],
        "C": ["baton request queued by partner", "baton request: the holder answers player 0's request first"],
    }, forbid={"C": ["baton=mine"]},
       match={"B": [r"baton granted epoch=5 .* to player 0"],
              "C": [r'panel visible=true label="[^"]*" button=true "Ask for command"']})]
    also += [f"part 3: {p}" for p in shot_problems(
        "C", third["C"], [([r"shot: drawn EventNotice on UIEventNotices: .*[Ii]s answering"], [])])]
    result.check(also=also)


def test_desync_guestdoom(play):
    # The guest, without the baton, activates a Dark Event that adds doom (Minor Breakthrough). Its frame only
    # modifies objects, so it stays on the guest (CoopStrategyRuleset). The guest checks the host's next merge
    # against its own campaign: the Alien HQ part of the fingerprints differs, the XComHQ part agrees.
    with pytest.raises(RunStopped, match="DESYNC") as stopped:
        play(Scenario({
            # the host's batch comes after the guest's Dark Event, which nothing tells the host about
            "A": HOST + ["1|@sendfp", "30|GiveResource Supplies 10", "1|@histinfo"],
            # the guest's DESYNC line stops the run within these 60 s; the @histinfo after it never runs
            "B": GUEST + ["1|@waitfp", "1|ActivateDarkEvent DarkEvent_MinorBreakthrough", "1|@deepfp", "60|@histinfo"],
        }))
    remote, local = (fp_parts(fp) for fp in re.search(r"DESYNC remote=(\S+) local=(\S+)", str(stopped.value)).groups())
    assert remote[0] == local[0], f"XComHQ parts differ: host {remote[0]}, guest {local[0]}"
    assert remote[1]["ahq"] != local[1]["ahq"], f"same Alien HQ part: host {remote[1]}, guest {local[1]}"


def test_monthend_guestclock(play):
    # The month ends on the guest's clock: the guest holds the baton, the cheat moves the month's end to now, and
    # the guest runs its Geoscape for a day (month-end report, Dark Events, Chosen and faction updates happen on its
    # machine). The host gets all of it by merges: the fingerprints agree at both barriers, and the host's clock
    # runs on from there with the baton back. No MeetAllFactions: the host queues a new-staff popup per faction
    # soldier, XComHQ carries it to the guest with the host's callback, and clicking it crashes the guest.
    result = play(Scenario({
        "A": FIXTURE_HOST + ["1|MeetAllChosen 1", "1|@deepfp", "1|@histinfo", "1|@grant",
                             "1|@waitfp 600", "1|@deepfp", "1|@histinfo", "1|@batonreq", "1|@waitbaton",
                             "1|@geotime 48", "1|@deepfp", "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waitbaton", "1|TriggerEndOfMonth", "1|@geotime 24", "1|@deepfp", "1|@sendfp", "1|@histinfo",
                      "1|@waitfp 600", "1|@deepfp", "1|@histinfo"],
    }, timeout=1500, **FIXTURE_START))
    host = [e["fp"] for e in result.events("A", "hist")]
    guest = [e["fp"] for e in result.events("B", "hist")]
    also = []
    if len(host) != 4 or len(guest) != 2 or host[2] != guest[0]:
        also.append(f"fingerprints after the guest's month end: A {host[2:3]}, B {guest[:1]}")
    else:
        before, after = fp_parts(host[1])[1], fp_parts(host[2])[1]
        also += [f"A: {name} part unchanged by the month end: {before[name]}" for name in ("ahq", "res")
                 if before[name] == after[name]]
    result.check({"B": ["baton=mine"]}, forbid={"A": ["blocked frame without baton"]},
                 match={"B": [r"geotime alert=eAlert_CouncilComm"]}, also=also)


def test_retaliation_projects(play):
    # Two scenarios in one campaign, one after the other (split_parts):
    # 1. Retaliation expiry: a Retaliation mission expires on the host's Geoscape while N_XPFirstChosenLocated is in
    #    progress (a cheat start has it from the first day). The expiry completes that objective, and the completion
    #    starts N_XPChosenLocated (X2StrategyElement_DefaultMissionSources.RetaliationOnExpire). The guest gets both
    #    objectives from the host's merges.
    # 2. Projects: research and facility construction started by the host finish while the guest holds the baton and
    #    runs the Geoscape; the guest clicks popups away (HQ projects do not complete while a UIAlert is open or the
    #    Geoscape screen is closed). The guest's Geoscape loop is about 4-6 weeks of game time.
    # The expiry goes first: in the projects' weeks a Retaliation of the game's own can expire and complete the
    # objective that the expiry needs in progress. The expiry changes no room, research or HQ project, and it leaves
    # the baton with the host, as the projects part starts. The expiry's steps make no use of the guest rules
    # (@hostrules 0), which the projects part needs from the start.
    obj = "@objstate N_XPFirstChosenLocated N_XPChosenLocated"
    # a round's scan runs 12 s of real time, and alerts stop it at times, so a round covers from a few hours to 4 days
    # of game time: 12 rounds of 10 s scans left about 7 days to spare in run
    # 20261209-101517-test_retaliation_projects-2oq7d5y6 and fell 6 hours short of the construction's end once the steps
    # between them got shorter (run 20261210-033102-test_retaliation_projects-ggdlhqtu); 14 rounds of 12 s finished it
    # in the last round (run 20261210-044205-test_retaliation_projects-n0apfmf_). @geotime 600 ran the clock 5 days
    # past the end, with no completion (run 20261210-043558-test_retaliation_projects-ecb2a352)
    geo_loop = ["1|@dismiss", "1|@geoscape", "2|@scan", "12|@time", "1|@screens"] * 20
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@spawnmission MissionSource_Retaliation Reward_None expires", "1|" + obj,
                                   "1|@geotime 30", "1|" + obj, "1|@sendfp", "1|@histinfo", NEXT_PART,
                                   # the cleared room's swap plays before the construction starts on it
                                   "3|@hud", "3|@clearroom 3", "5|@construct 3 Laboratory", "3|@hud",
                                   "2|@research AlienBiotech", "2|@time", "1|@grant", "1|@waitfp 500", "1|@rooms",
                                   "1|@time", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@waitfp", "1|" + obj, "1|@histinfo", NEXT_PART,
                                    "1|@waitbaton", "2|@time", "1|@geoscape"] + geo_loop
             # the guest's rooms swap after its return to the Avenger HUD; no step waits for the swap
             + ["1|@pause", "1|@dismiss", "2|@hud", "5|@rooms", "1|@time", "1|@sendfp", "1|@histinfo"],
    }, timeout=900))
    expiry, projects = split_parts(result.logs, 2)
    also = [f"retaliation expiry part: {p}" for p in line_problems(expiry, {
        "A": ["objstate N_XPFirstChosenLocated=in_progress", "geotime alert=eAlert_MissionExpired"],
        "B": ["objstate N_XPFirstChosenLocated=complete", "objstate N_XPChosenLocated=in_progress"],
    }, match={"A": [r"spawnmission source=MissionSource_Retaliation .* expires=true"]})]
    also += [f"projects part: {p}" for p in line_problems(projects, {
        "A": ["construct 3 Laboratory started", "research started AlienBiotech",
              "room 3 swap AVG_ER_BuildState_A -> AVG_Laboratory_A", "projects=0 techs=21 facilities=19"],
        "B": ["baton=mine", "room 3 swap AVG_ER_A -> AVG_ER_BuildState_A", "projects=0 techs=21 facilities=19"],
    })]
    result.check(also=also)


def test_chosen_contact(play):
    # The host activates the Chosen and contacts a region that an unmet Chosen controls. The contact meets that Chosen
    # and, as N_XPFirstChosenLocated is in progress (a cheat start has it from the first day), completes that objective
    # (XComGameState_WorldRegion.AttemptMeetChosen). The guest gets both from the host's merges.
    obj = "@objstate N_XPFirstChosenLocated N_XPChosenLocated"
    result = play(Scenario({
        "A": HOST + ["1|ActivateChosen", "1|" + obj, "1|@contactchosen", "1|" + obj, "1|@chosenstate", "1|@sendfp",
                     "1|@histinfo"],
        "B": GUEST + ["1|@waitfp", "1|" + obj, "1|@chosenstate", "1|@histinfo"],
    }))
    contact = re.search(r"contactchosen region=\S+ chosen=(\S+) met=true", result.logs["A"])
    also = [] if not contact or f"chosenstate {contact.group(1)} met=true" in result.logs["B"] else \
        [f"B: {contact.group(1)} not met"]
    result.check({
        "A": ["objstate N_XPFirstChosenLocated=in_progress", "objstate N_XPFirstChosenLocated=complete"],
        "B": ["objstate N_XPFirstChosenLocated=complete"],
    }, match={"A": [r"contactchosen region=\S+ chosen=\S+ met=true"]}, also=also)


def sitrep_alert_before(text: str, end: int, time: str) -> bool:
    """The Sitrep Intro alert's line is among the lines stamped `time` that run up to `end` (blank lines and a warning's
    indented lines skipped): the co-op chat and player panel can log their hiding under the mission screen between
    the alert and the warning, at the same time."""
    while end > 0:
        start = text.rfind("\n", 0, end - 1) + 1
        line = text[start:end].strip()
        end = start
        if not line.startswith("["):
            continue
        if not line.startswith(f"[{time}] "):
            return False
        if "Sitrep Intro alert seen" in line:
            return True
    return False


def screen_lookup_warnings(logs):
    # "Accessed None 'Screens'": a lookup of a screen by its exact class found none (UIScreenStack.GetScreen). The
    # game's own UIStrategyScreenListener logs a few while the Avenger loads, before its HUD exists, and
    # XComHQPresentationLayer.OnMissionSelected logs one when the first mission with a sitrep opens: the Sitrep
    # Intro alert opens over the mission screen that OnMissionSelected then takes from the top of the stack. That
    # alert's "Sitrep Intro alert seen" line comes shortly before the warning, at the same time.
    found = []
    for key, text in logs.items():
        others = []
        for match in SCREEN_LOOKUP.finditer(text):
            time, function = match.groups()
            sitrep = (function.startswith("XComGame.XComHQPresentationLayer:OnMissionSelected:")
                      and sitrep_alert_before(text, match.start(), time))
            if not sitrep and not function.startswith("XComGame.UIStrategyScreenListener:"):
                others.append(function)
        if others:
            found.append(f"{key}: {len(others)} screen lookups found none, first in {others[0]}")
    return found


def georegions_problems(logs: dict[str, str]) -> list[str]:
    """The checks of test_georegions_geoactions' georegions part, on that part of each log."""
    # made without the baton, these frames stay on that machine: its Avenger flies, its intel and supplies pay,
    # its launch starts and its clock moves on that machine alone
    region_frames = [f"local frame without baton: CC {frame}"
                     for frame in ("Set Pending Point Of Travel", "Airship Course Change", "Initiate Making Contact",
                                   "Initiate Building Outpost", "Trigger Making Contact Event",
                                   "Trigger Event POI Selected", "Store cross continent mission reference",
                                   "Preparing Tactical Battle", "Enter Squad Select Event Hook", "Geoscape Pause")]
    a, b = logs["A"], logs["B"]
    also = []
    if a.count("baton prompt answered: hand it over") != 6:
        also.append("A: the host did not answer the guest's six actions")
    if b.count("edit screen UIAlert opened without baton") != 2:
        also.append("B: the point of interest and relay alerts did not each wait for the baton")
    host_scale = re.search(r"CoopHarness: time history=\S+ rules=\S+ geoscape=\S+ scale=(\S+)", a)
    if not host_scale or float(host_scale.group(1)) == 0:
        also.append(f"A: the host's clock did not run while the guest left the Geoscape: {host_scale and host_scale.group(0)}")
    clocks = re.findall(r"CoopHarness: time history=(\S+)", b)
    if len(clocks) < 2 or clocks[0] != clocks[1]:
        also.append(f"B: leaving the Geoscape changed the guest's history clock: {clocks[:2]}")
    setup = re.search(r"regionsetup contact=(\d+):\S+ relay=(\d+):", a)
    contact, relay = setup.groups() if setup else (r"\d+", r"\d+")
    for name in ("geostate", "georegions"):
        states = {key: re.findall(rf"CoopGeoAction: {name}(.*)", text) for key, text in logs.items()}
        if len(states["A"]) != 1 or states["A"] != states["B"]:
            also.append(f"the {name} lines differ: {states}")
    return also + line_problems(logs, {
        "A": ["regionsetup contact="],
        "B": ["guest locked Launch on UIMission_GOps",
              "guest refused Launch on UIMission_GOps: only the host launches missions",
              "guest Launch on UIMission_GOps waits for the baton", "waitlineup found=UISquadSelect",
              "dropped frame without baton (Geoscape Pause)", "alertyes eAlert_Contact disabled=false",
              "alertyes eAlert_NewScanningSite disabled=false", "alertyes eAlert_Outpost disabled=false"],
    }, forbid={"A": region_frames, "B": region_frames},
       match={"A": [rf"georegions.* {contact}:1c(\s|$)", rf"georegions.* {relay}:2o(\s|$)"],
              "B": [r"geoscape action Launch \d+ without baton: asking", r"geoscape action Launch \d+ runs with the baton",
                    rf"geoscape action Contact {contact} without baton: asking",
                    rf"geoscape action Contact {contact} runs with the baton",
                    r"geoscape action Press \d+ without baton: asking", r"geoscape action Press \d+ runs with the baton",
                    rf"geoscape action Select {contact} without baton: asking",
                    rf"geoscape action Select {contact} runs with the baton", FLYING]})


def geoactions_problems(logs: dict[str, str]) -> list[str]:
    """The checks of test_georegions_geoactions' geoactions part, on that part of each log."""
    # made without the baton, these frames stay on that machine and its Avenger never moves
    geo_frames = [f"local frame without baton: CC {frame}"
                  for frame in ("Set Pending Point Of Travel", "Airship Course Change", "Update Scanning Site")]
    # a scan runs on the running clock of the player who started it (an alert can stop a scan half a second after it
    # starts: each scan click's step reads the clock every 0.1 s and logs each change)
    scanning = r"waitscanclick top=\S+ baton=true timescale=43200 "
    a = logs["A"]
    also = []
    if a.count("baton prompt answered: hand it over") != 2:
        also.append("A: the host did not answer the guest's two actions")
    if len(re.findall(r"geoscape action Select \d+ runs with the baton", a)) != 2:
        also.append("A: a site the host picked (mission bar, mesh) did not wait for the baton")
    states = {key: re.findall(r"CoopGeoAction: geostate (.*)", text) for key, text in logs.items()}
    if len(states["A"]) != 1 or states["A"] != states["B"]:
        also.append(f"the Geoscape states differ: {states}")
    return also + line_problems(logs, {
        "A": ["baton request queued by partner", "click3d poi=", "dialogyes title=",
              "blocked frame without baton (starts a scan)", "geoscape action Scan 0 without baton: taking it",
              "geoscape action Scan 0 runs with the baton"],
        "B": ["the Avenger landed, handing over the requested baton",
              "blocked frame without baton (starts a scan)", "geoscape action Scan 0 without baton: asking",
              "geoscape action Scan 0 runs with the baton", "geoscape: control leaves while scanning, scan stopped"],
    }, forbid={"A": geo_frames, "B": geo_frames},
       match={"A": [r"geoscape action Select \d+ without baton: taking it", r"geoscape action Select \d+ runs with",
                    FLYING, scanning],
              "B": [r"geoscape action Select \d+ without baton: asking", r"geoscape action Select \d+ runs with",
                    FLYING, scanning]})


def test_georegions_geoactions(play):
    # Geoscape actions of the guest without the baton, whose Geoscape watches the holder's clock: two scenarios in one
    # campaign, one after the other (split_parts). A site picked on the map flies the Avenger there, and a scan runs,
    # on the clock of the player who starts it: each action waits for the baton, then runs
    # (CoopEditGate.HoldGeoAction). The georegions part, in order:
    # 1. the host closes the new campaign's point of interest alert, which keeps its Geoscape paused, and its clock
    #    runs. The guest leaves the Geoscape: leaving pauses the guest's Geoscape, and its pause frame would put the
    #    host's running clock into the guest's history alone; the guest's history keeps the host's last saved time.
    #    Then the host pauses, which saves its clock into both histories.
    # 2. the guest clicks Make Contact on a region next to the starting region: the click asks, the host says yes,
    #    the guest confirms the alert and the Avenger flies there on the guest's clock (the contact is free:
    #    @regionsetup).
    # 3. the guest presses the controller's A button on a point of interest on the farthest continent: it asks, the
    #    host says yes, the guest confirms leaving the contact scan, and the Avenger flies there.
    # 4. the guest clicks the label of the region of step 2: as step 3.
    # 5. a second point of interest's alert opens on the guest: it asks, the host says yes, the guest confirms the
    #    alert and leaving the contact scan, and the Avenger flies there.
    # 6. the host flies the Avenger back to Resistance HQ, in the region of a guerrilla op.
    # 7. the guest opens the op's mission screen and clicks Launch: only the host launches missions, and the button
    #    refuses the click.
    # 8. with the host rules off on the guest, the guest clicks Launch again: it asks, the host says yes, and the
    #    launch runs on the guest, which backs out of Squad Select and hands the baton back.
    # 9. the guest clicks Build Relay on the region in contact and confirms the alert: the alert asks, the host says
    #    yes, and the Avenger flies there.
    # The host takes the baton back after each landing. The guest also asks for the baton after each action, so
    # the step list runs on a build where an action does not wait for the baton too. The geoactions part, in order:
    # 1. the guest clicks the pin of the first point of interest, on the continent farthest from Resistance HQ: it
    #    asks, the host says yes, and the Avenger flies on the guest's clock. The host takes the baton back during
    #    the flight: its request waits for the landing.
    # 2. the guest clicks the Scan button there: it asks, the host says yes, and the guest scans. The host clicks the
    #    second point of interest in the mission bar: it takes the baton, the guest's scan stops, the host confirms
    #    leaving the first site's scan, and the Avenger flies on the host's clock.
    # 3. the host hands the baton over and clicks the first point of interest's mesh on the globe: it takes the
    #    baton, confirms leaving the second site's scan, and the Avenger flies on its clock.
    # 4. the host hands the baton over and presses the scan key: it takes the baton back and scans, then pauses.
    # A point of interest is named by its scan length in days (@spawnpoi, one of each length): both parts use the
    # two the georegions part spawns. The georegions part goes first: the geoactions part ends with the Avenger at a
    # point of interest it can still scan, so a flight from there asks to leave that scan, which georegions' first
    # flight does not answer, and with the host's clock paused, which georegions needs running. The georegions part
    # ends with the Avenger at a region in contact (no scan to leave), the host holding the baton and its clock
    # running, as the geoactions part starts. Each part's @dismiss closes an alert that, as an edit screen
    # (CoopEditGate.EditAlerts), would hold the baton. The georegions part dismisses twice: a red screen the new
    # campaign's load raised (lab only: players start with -noRedScreens) can reach the stack before the point of
    # interest alert opens, and the alert waits until the Geoscape is the top screen (CHHelpers.GeoscapeReadyForUpdate),
    # so it opens just after the first @dismiss closed the red screen (run 20261209-102039-...-0x6vro4x).
    take = ["1|@batonreq", "1|@waitbaton"]
    answer = ["1|@waitprompt", "1|@batonanswer yes", "1|@waitnobaton"]
    result = play(Scenario({
        "A": HOST + ["2|@spawnpoi 20", "1|@spawnpoi 25", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
                     "1|@regionsetup", "1|@dismiss", "1|@dismiss", "1|@screens", "1|@geoscape", "1|@sendfp",
                     # the host's clock runs 10 s before its @pause, for the guest's watched clock to move
                     "1|@time", "10|@pause", "1|@time"]
        + answer + ["1|@waitarriveregion 0 240"] + take
        + answer + ["1|@waitarrive 20 240"] + take
        + answer + ["1|@waitarriveregion 0 240"] + take
        + answer + ["1|@waitarrive 25 240"] + take
        + ["1|@flyhome", "1|@waitarrivehome 300", "1|@sendfp"]
        + answer + ["1|@waitbaton"]
        + answer + ["1|@waitarriveregion 1 240"] + take
        + ["1|@sendfp", "1|@geostate", "1|@histinfo", NEXT_PART,
           "1|@dismiss", "1|@geoscape",
           "1|@waitprompt", "1|@batonanswer yes", "1|@waitnobaton", "1|@waitflying 60", "1|@batonreq", "1|@waitbaton",
           "1|@waitprompt", "1|@batonanswer yes", "1|@waitnobaton", "1|@waitholderscan 60",
           "1|@clickicon 25", "1|@waitbaton", "1|@dialogyes 30", "1|@waitarrive 25 240",
           "2|@grant", "1|@waitnobaton", "2|@click3d 20", "1|@waitbaton", "1|@dialogyes 30", "1|@waitarrive 20 240",
           "2|@grant", "1|@waitnobaton", "2|@scankey", "1|@waitbaton", "1|@pause", "1|@sendfp",
           "1|@geostate", "1|@histinfo"],
        "B": GUEST + ["1|@geoscape", "1|@waitfp 300",
                      # the guest watches the host's clock run 10 s before its next @time line
                      "1|@time", "1|@closescreen UIStrategyMap", "1|@time", "1|@geoscape", "10|@time",
                      "1|@contact 0", "1|@alertyes eAlert_Contact 120"] + take
        + ["1|@waitarriveregion 0 240", "1|@waitnobaton", "3|@padpress 20", "1|@dialogyes 60"] + take
        + ["1|@waitarrive 20 240", "1|@waitnobaton", "3|@regionclick 0", "1|@dialogyes 60"] + take
        + ["1|@waitarriveregion 0 240", "1|@waitnobaton", "3|@poialert 25",
           "1|@alertyes eAlert_NewScanningSite 120", "1|@dialogyes 60"] + take
        + ["1|@waitarrive 25 240", "1|@waitnobaton", "1|@waitfp 300", "1|@waitmaptop 60",
           "2|@openmission MissionSource_GuerillaOp", "2|@launchbutton", "2|@screens",
           "1|@closescreen UIMission", "1|@closescreen UISquadSelect", "1|@waitmaptop 60", "1|@screens",
           "1|@hostrules 0", "2|@openmission MissionSource_GuerillaOp", "2|@launchbutton", "1|@waitbaton",
           "1|@waitlineup 120", "2|@closescreen UISquadSelect", "1|@waitmaptop 60",
           "1|@grant", "1|@hostrules 1", "1|@screens", "3|@outpost 1", "1|@alertyes eAlert_Outpost 120"] + take
        + ["1|@waitarriveregion 1 240", "1|@waitnobaton", "1|@waitfp 300", "1|@geostate", "1|@histinfo", NEXT_PART,
           # the host clicks as soon as the guest's scan runs and takes the baton within seconds: the guest's
           # "scan stopped" shows that its scan ran
           "1|@geoscape", "8|@clicksite 20", "1|@waitbaton", "1|@waitarrive 20 240", "1|@waitnobaton",
           "3|@scanbutton", "1|@waitarrive 25 240", "1|@waitbaton", "1|@waitnobaton",
           "1|@waitarrive 20 240", "1|@waitbaton", "1|@waitnobaton", "1|@waitfp 300", "1|@geostate",
           "1|@histinfo"],
    }, timeout=3000))
    regions, actions = split_parts(result.logs, 2)
    result.check(also=[f"georegions part: {p}" for p in georegions_problems(regions)]
                 + [f"geoactions part: {p}" for p in geoactions_problems(actions)] + screen_lookup_warnings(result.logs))


# the host's clock (@time): its Geoscape time and time scale; a scan runs at XGGeoscape.TWELVE_HOURS
HOST_TIME = re.compile(r"CoopHarness: time history=\S+ rules=\S+ geoscape=(\d+)-(\d+)-(\d+)\+(\d+)s scale=(\S+)")
SCAN_SCALE = 43200


def scan_resumed_problems(log: str) -> list[str]:
    """The host kept control, and its scan, which the prompt paused, went on: two or more @time lines between the answer
    and the next prompt, each at the scan's time scale and each later than the one before. Both prompts came while
    the Geoscape scanned."""
    start = log.find("baton prompt answered: keep it")
    end = log.find("baton prompt: player 1 asks", start)
    if start < 0 or end < 0:
        return ["A: no prompt after the host kept control"]
    times = [(tuple(map(int, m.groups()[:4])), float(m[5])) for m in HOST_TIME.finditer(log, start, end)]
    found = [] if len(times) >= 2 else [f"A: {len(times)} @time lines after the host kept control, not 2"]
    found += [f"A: time scale {scale} after the host kept control, not the scan's" for _, scale in times
              if scale != SCAN_SCALE]
    if any(a >= b for (a, _), (b, _) in zip(times, times[1:])):
        found.append(f"A: the Geoscape clock stood after the host kept control: {times}")
    prompts = len(re.findall(r"baton prompt: player 1 asks for control for soldier \d+ while this Geoscape scans", log))
    if prompts != 2:
        found.append(f"A: {prompts} prompts while the Geoscape scanned, not 2")
    return found


# a host whose Geoscape can scan the Avenger's starting site, the Resistance HQ, once its faction has met XCOM
# (MeetAllFactions, XComGameState_Haven.CanBeScanned). The new campaign's opening alerts are closed by class, and the
# factions' new-soldier alerts with their movies are clicked away before it hosts (test_guide_campaign).
SCAN_HOST = ["2|@newcampaign", "1|@waitstrategy", "1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens",
             "1|@closescreen UIAlert", "2|@hud", "1|MeetAllFactions 1", "2|@alerts all 180", "1|@hud",
             "1|@hostcoop {port}", PER_PLAYER, "1|@waitconn", "1|@waitloaded 1"]

# A game event (a new mission site, say) can open an alert on the host's Geoscape while the guest's second request is on
# its way: the alert stops the scan, the host is no longer busy, hands the request over without a prompt, and the host's
# @waitprompt times out (run 20261202-232458: the alert came 1 s after the signal and the request 1.6 s after it). The
# date of such an event depends on the campaign, so the run is played again, on a new campaign, to check the prompt:
# at most SCAN_ATTEMPTS runs, and only after a stop whose log shows that alert.
SCAN_ATTEMPTS = 3


def alert_stopped_scan(log: str) -> bool:
    """A's log shows an alert over the Geoscape between its signal and the request it handed over without a prompt
    (no prompt for that request came first)."""
    signal = log.find("CoopHarness: signal sent")
    if signal < 0:
        return False
    handed = log.find("nothing here needs control", signal)
    prompt = log.find("baton prompt: player 1 asks", signal)
    return handed >= 0 and (prompt < 0 or prompt > handed) and "player panel: hidden over UIAlert" in log[signal:handed]


def stopped_log(stopped: RunStopped) -> str:
    """The log of the copy a stopped run names in its message ("log: PATH"), empty when there is none."""
    found = re.search(r"log: (.+)$", str(stopped), re.M)
    path = Path(found.group(1).strip()) if found else None
    return path.read_text(encoding="utf-8", errors="replace") if path and path.is_file() else ""


def play_scan(play, scenario: Scenario):
    """play(scenario), again after a stop that an alert on the host's scan caused (alert_stopped_scan on the stopped
    copy's log); any other stop, and the stop of the last attempt, is raised."""
    for attempt in range(1, SCAN_ATTEMPTS + 1):
        try:
            return play(scenario)
        except RunStopped as stopped:
            if attempt == SCAN_ATTEMPTS or not alert_stopped_scan(stopped_log(stopped)):
                raise
            print(f"attempt {attempt}: an alert stopped the host's scan before the request, playing the test again")


def test_soldier_request(play):
    # A guest's screen for one of its own soldiers (CoopSession.REQUEST_SOLDIER), two parts in one campaign:
    # 1. the host scans on the Geoscape. The guest watches the scan, goes back to the Avenger and opens the loadout of
    #    the soldier the host gave it. The handover would stop the scan, so the host gets the prompt, which names the
    #    loadout and the scan. The scan pauses under the prompt, as under every dialog over the Geoscape. The host
    #    keeps control: the guest's loadout closes, its toast says so, and the scan goes on. The host's scan takes 10
    #    days (@scanlength): the alert at a scan's end would pause the Geoscape, and a guest's request would then get
    #    control at once, with no prompt. The host signals once its Geoscape scans with nothing over it; the guest
    #    opens the loadout again after the signal, and this time the host says yes: its scan stops, and each player's
    #    toast says why. The guest closes the loadout, and the host takes control back.
    # 2. the host is on the Avenger. The guest opens the soldier's customization from its Armory menu and gets control
    #    at once, without a prompt. The host opens research, an edit screen, which takes control back: the guest's
    #    customization holds control, the guest's toast says that control goes when the screen closes, and the host's
    #    wait dialog says what the guest does. The guest closes the customization, and the host gets control.
    # A game alert over the host's scan before the second request (see play_scan) plays the test again.
    result = play_scan(play, Scenario({
        "A": ["1|@playername Ann"] + SCAN_HOST
        + ["1|@give 0 1", "1|@dismiss", "1|@screens", "1|@geoscape", "1|@scanlength 10", "3|@scankey", "1|@waitprompt",
           "1|@batonanswer no", "1|@time", "1|@time", "1|@waitscanning 60", "1|@signal", "1|@waitprompt",
           "1|@batonanswer yes", "1|@waitnobaton", "1|@waitfp 300", "1|@batonreq", "1|@waitbaton", "2|@closescreen UIStrategyMap", "2|@screens", "1|@sendfp",
           NEXT_PART,
           "1|@waitnobaton", "3|@open research", "2|@screens", "1|@waitbaton", "2|@screens",
           "1|@closescreen UIChooseResearch", "1|@sendfp", "1|@histinfo"],
        "B": ["1|@playername Bob"] + GUEST
        + ["1|@geoscape", "1|@waitholderscan 120", "1|@closescreen UIStrategyMap", "2|@loadout 0",
           "1|@waittoast kept command", "1|@waitsignal 120", "0|@loadout 0", "1|@waitbaton",
           "3|@closescreen UIArmory_Loadout", "1|@sendfp", "1|@waitnobaton",
           "1|@waitfp 300", NEXT_PART,
           "1|@fopen armory 0", "2|@fopen customize", "1|@waitbaton", "1|@waitgrantreq",
           "2|@screens", "3|@closescreen UICustomize_Menu", "1|@waitnobaton",
           "1|@closescreen UIArmory_MainMenu", "1|@waitfp 300", "1|@histinfo"],
    }, timeout=1500))
    scan, customize = split_parts(result.logs, 2)
    result.check(also=scan_resumed_problems(scan["A"]) + [f"scan part: {p}" for p in line_problems(scan, {
        "A": ["baton prompt answered: keep it", "geoscape: the scan the prompt paused goes on",
              "baton prompt answered: hand it over", "geoscape: control leaves while scanning, scan stopped"],
        "B": ["baton request: the holder said no", "toast: Ann kept command",
              "geoscape: player 0's scan stopped as control comes here"],
    }, forbid={"B": ["baton requested (taking it)"]},
        match={"A": [r"toast: Your scan stopped: Bob has command for .+'s loadout"],
               "B": [r"baton requested \(for soldier \d+\)", r"toast: Ann's scan stopped: you have command for .+'s loadout"]})]
        + [f"customize part: {p}" for p in line_problems(customize, {
            "A": ["baton request queued by partner: Customizing a soldier",
                  "wait dialog: the holder's screen holds control (Customizing a soldier)", "baton grant received"],
            "B": ["baton request deferred: edit screen open", "toast: Ann takes command when you close this screen",
                  "last edit screen closed, handing over the requested baton"],
        }, forbid={"A": ["baton prompt: player 1 asks"], "B": ["baton requested (taking it)"]},
            match={"A": [r"baton request of player 1 for its soldier \d+: nothing here needs control, handed over"]})]
        # the host's wait dialog over its research screen (the stack logged top first)
        + ([] if re.search(r"CoopHarness: screens .*UIProgressDialogue.*UIChooseResearch", customize["A"])
           else ["customize part: A: no wait dialog over the host's research screen"]))
