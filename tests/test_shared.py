"""Shared turns in missions (CONTRIBUTING "Shared turns"): the host launches with TurnMode=Shared (@turnmode shared), and
the players act in one XCOM turn, one action at a time, under a token the host keeps (CoopSharedTurn). A hosts as Ann,
B joins as Bob (player 1), C as player 2.

A guest asks for the token by confirming an action of its own soldier: its ruleset refuses the submission, keeps the
action and re-issues it once the host grants the token (a hand-over without the initiative's begin); after one action
it returns the token with its frames. Each action reaches every guest before the next one starts (@waitshared: the
token is free and this copy shows the newest frame). End Turn marks a player ready; the host ends the XCOM turn once
every player is.
"""
import re
import statistics

import pytest

from coopkit.game import PacketSim
from coopkit.runner import Scenario, line_problems
from tests.test_mission import LAUNCH, NAME_STEP, SQUAD
from tests.test_relay import MISSION, guest
from tests.test_strategy import GUEST, HOST, HOST_FROM_PAUSE, NEXT_PART, PART_LINE, PER_PLAYER, split_parts
from tests.test_tactical import SQUAD6


@pytest.fixture(autouse=True)
def net_probe(monkeypatch):
    """Every copy of a shared-turn run logs its link (the net probe, <run>\\heap\\<tag>\\<pid>.net): a link lost one
    way in the shared turn (live game 2026-12-05) then shows whether the sender kept its pieces unsent or the receiver
    acked them and read none (CONTRIBUTING, the net probe)."""
    monkeypatch.setenv("COOP_NET_PROBE", "1")


SHARED = "1|@turnmode shared"
# the new campaign's opening alert: the Avenger shows it once it has loaded; close by class twice, as a second alert
# can stack behind it
OPENING_ALERTS = ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens", "1|@closescreen UIAlert"]
# the host's grants of the token, in order (CoopSharedTurn.GrantLocal and HostStep)
GRANT = re.compile(r"shared turn: token granted to player (\d+) \(grant \d+\)")
TURN_BEGINS = "shared turn begins: initiative"
ALL_READY = "shared turn: every player is ready: the host ends the XCOM turn"
# @lookshot: the hit chance the game computes for a soldier's standard shot, and the one the HUD's reticle shows
LOOK = re.compile(r"lookshot unit=(\d+) owner=(-?\d+) controller=(-?\d+) local=(\d+) selected=(\w+) target=(\d+) hit=(-?\d+)")
SHOWN = re.compile(r"lookshot shown unit=(\d+) aim=(-?\w+) raised=(\w+)")
# the look-only input without a selected soldier: XComTacticalInput's ActiveUnit_Moving logs it on each tick
NO_ACTIVE = "Accessed None 'ControllingUnitVisualizer'"
# a watching machine's targeting closed by its own confirm or cancel: the move input it asked for, which the replay
# refuses, is given back (CoopTacticalController.SetInputState)
INPUT_BACK = "input: the move input given back to this watching machine as its targeting closed"
# a Muton dropped where a soldier of each player without a Reaper's Shadow can shoot it (@dropunit ... seen noshadow)
NOSHADOW_DROP = r"dropunit Muton team=eTeam_Alien unit=\d+ group=\d+ scamper=true seen=true hidden=false noshadow=true tile="


def last_ustate(text: str, ability: str, who: str) -> list[str]:
    """The unit lines of the last "@ustate ABILITY WHO" of a log: every unit as of the last frame in which WHO used
    ABILITY."""
    head = f"ustate {ability} {who}"
    start = max(text.rfind(f"ustate-frame {ability} {who} "), text.rfind(f"{head} none"))
    return re.findall(re.escape(head) + r" (unit=.*)", text[start:]) if start >= 0 else []


def same_units(logs: dict[str, str], keys: str, ability: str, who: str) -> list[str]:
    """Each copy's units (keys: its log keys, the first one the reference) as of the last frame in which WHO used
    ABILITY are the same, and that frame exists."""
    first = last_ustate(logs.get(keys[0], ""), ability, who)
    if not first:
        return [f"{keys[0]}: no units after {ability} by {who}"]
    return [f"{key}: units after {ability} by {who} differ from {keys[0]}'s: {units} vs {first}"
            for key in keys[1:] if (units := last_ustate(logs.get(key, ""), ability, who)) != first]


def grant_problems(text: str) -> list[str]:
    """In the first shared turn the token goes to the host, the guest, the host and the guest again, before the host
    ends the turn."""
    begin, end = text.find(TURN_BEGINS), text.find(ALL_READY)
    if begin < 0 or end < 0:
        return [f"A: no shared turn that ended with every player ready (begin {begin}, end {end})"]
    slots = GRANT.findall(text, begin, end)
    return [] if slots[:4] == ["0", "1", "0", "1"] else [f"A: grants in the first turn went to players {slots}"]


def ready_problems(text: str) -> list[str]:
    """The host ends the turn only after both players pressed End Turn: not after the host's alone."""
    host = text.find("shared turn: player 0 is ready")
    bob = text.find("shared turn: player 1 is ready")
    end = text.find(ALL_READY)
    if min(host, bob, end) < 0:
        return [f"A: ready lines missing (host {host}, player 1 {bob}, turn end {end})"]
    return [] if host < bob < end else [f"A: the turn ended at {end}, the host was ready at {host}, player 1 at {bob}"]


def look_problems(a: str, b: str) -> list[str]:
    """For each soldier both copies looked at, the hit chance on the same target is the same, and each copy's HUD
    shows the hit chance its game computed."""
    found = []
    seen = {}
    for key, text in (("A", a), ("B", b)):
        looks = LOOK.findall(text)
        shown = SHOWN.findall(text)
        if len(looks) != len(shown) or not looks:
            found.append(f"{key}: {len(looks)} looks, {len(shown)} shown aims")
        for (unit, _, _, _, _, target, hit), (shown_unit, aim, raised) in zip(looks, shown):
            seen.setdefault(unit, {})[key] = (target, hit)
            if shown_unit != unit or aim != hit or raised != "true":
                found.append(f"{key}: unit {unit} hit {hit}, but the HUD showed unit {shown_unit} aim {aim} raised={raised}")
    for unit, by in seen.items():
        if len(by) == 2 and by["A"] != by["B"]:
            found.append(f"unit {unit}: (target, hit) on A {by['A']}, on B {by['B']}")
    if len([u for u, by in seen.items() if len(by) == 2]) < 2:
        found.append(f"fewer than two soldiers looked at on both copies: {seen}")
    return found


def hud_confirm_problems(key: str, text: str, refused: str) -> list[str]:
    """The HUD's fire button reaches the ruleset's gate: between the HUD's targeting of @lookshot ... confirm and the
    confirm's return, the gate refuses the shot of another player's soldier (refused: its line)."""
    end = text.find("lookshot confirm via=hud")
    if end < 0:
        return [f"{key}: no confirm through the HUD (lookshot confirm via=hud)"]
    between = text[text.rfind("lookshot shown unit=", 0, end):end]
    return [] if re.search(refused, between) else [f"{key}: no gate line in the HUD's confirm: {between[-400:]!r}"]


def kept_problems(text: str) -> list[str]:
    """B's kept actions: the first three go out as confirmed (no frame came between the confirm and the grant); the
    fourth, confirmed while Ann held the token and then acted, is dropped with one notice and the game's negative cue,
    and Bob acts again with the token he got. The move Bob cancelled with Escape before the third neither went out nor
    was dropped."""
    kept = re.findall(r"kept action (re-issued|dropped):", text)
    if kept != ["re-issued"] * 3 + ["dropped"]:
        return [f"B: kept actions went {kept}, not three re-issued and then one dropped"]
    after = text[text.find("kept action dropped:"):]
    if not re.search(r"toast shown: The situation changed\. Give the order again\.[\s\S]*"
                     r"commit allowed: player 1 holds the token: StandardMove[\s\S]*token returned \(acted\)", after):
        return ["B: after the dropped action no notice, or no move of Bob's with the token he held"]
    if "sound: NegativeSelection2Cue (kept action dropped)" not in after:
        return ["B: the dropped action played no negative cue"]
    return []


# a shot's kept-order lines on B (CoopKeptOrderView.LogDrawn): the parts drawn, and a puck shown but not drawn
KEPT_DRAWN = re.compile(r"\[(\d+\.\d+)\] CoopContent: shot: drawn kept order on the map: Bob path( puck)?")
PUCK_UNDRAWN = r"\[{time}\] CoopContent: shot: kept order mark not drawn: Bob puck at tile (\S+): (.+)"


def kept_drawn_problems(text: str) -> list[str]:
    """A shot of B's drew the ribbon of Bob's kept move, and its puck too unless the puck's tile was off screen or the
    map stood between it and the camera. Run 20261208-004031-test_shared_turn-k6j_ude_ drew the ribbon but not the
    puck, with no line then of why; in run 20261208-011159-test_shared_turn-kafm0fz1 the puck's tile was off screen
    (@move orders a soldier the camera does not show; the shot showed Ann's soldier). A puck on screen in the camera's
    clear sight that did not draw fails."""
    shots = KEPT_DRAWN.findall(text)
    if not shots:
        return ["B: the renderer drew no ribbon of Bob's kept move"]
    unseen = []
    for time, puck in shots:
        if puck:
            return []
        why = re.search(PUCK_UNDRAWN.format(time=re.escape(time)), text)
        if why and ("off screen" in why[2] or "blocked by the map" in why[2]):
            return []
        unseen.append(f"at tile {why[1]}: {why[2]}" if why else "with no line why")
    return [f"B: the renderer drew the ribbon of Bob's kept move but not its puck ({'; '.join(unseen)})"]


def cancel_problems(a: str, b: str) -> list[str]:
    """Bob's move, kept while Ann held the token, showed on both maps (B drew its ribbon, and its puck unless its tile
    is off screen or the map hides it from the camera: kept_drawn_problems), and Escape took it back: B withdrew the
    request and played the menu's close sound, the marks went on both copies, no notice showed, and his shot after it
    showed as an aim on both copies."""
    found = []
    start = b.find("inputkey Escape: press and release")
    if start < 0:
        return ["B: no Escape (@inputkey Escape)"]
    before, after = b[:start], b[start:]
    if not re.search(r"kept marks: Bob move unit \d+ target 0 path [1-9]", before):
        found.append("B: Bob's kept move showed no marks before Escape")
    found += kept_drawn_problems(before)
    cancel = after.find("kept action cancelled (Escape): ability")
    if cancel < 0:
        return found + ["B: Escape cancelled no kept action"]
    for line in ("sound: MenuClose (kept action cancelled)", "token request withdrawn by player 1", "kept marks: Bob off"):
        if line not in after:
            found.append(f"B: after Escape no \"{line}\"")
    shot = after.find("commit held: player 1 waits for the token (holder 0): StandardShot")
    if re.search(r"toast shown: (The situation changed|The turn was interrupted|Order cancelled)", after[:max(shot, 0)]):
        found.append("B: the cancel showed a notice")
    if not re.search(r"kept marks: Bob aim unit \d+ target [1-9]", after):
        found.append("B: Bob's kept shot showed no aim mark")
    move = re.search(r"kept marks: Bob move unit \d+ target 0 path [1-9]", a)
    if not move:
        return found + ["A: Bob's kept move showed no marks"]
    rest = a[move.end():]
    for line in ("shared turn: player 1 withdraws its request", "kept marks: Bob off", "kept marks: Bob aim unit"):
        if line not in rest:
            found.append(f"A: after Bob's kept move no \"{line}\"")
    return found


def camera_problems(key: str, text: str) -> list[str]:
    """Each @cameras step of a copy found no unit's targeting camera left (CoopTacticalRuleset.LogCameras)."""
    counts = re.findall(r"cameras \(@cameras\)[\s\S]*?targeting cameras: (\d+)", text)
    return [] if counts and set(counts) == {"0"} else [f"{key}: targeting cameras at each @cameras step: {counts}"]


LEASE_SHOWN = re.compile(r"\[(\d+\.\d+)\] CoopShared: lookshot shown unit=")
LEASE_GRANT = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn: token granted to player 1 ")
LEASE_CLOSED = re.compile(r"\[(\d+\.\d+)\] CoopShared: input: targeting closed for soldier \d+: [^\r\n]*are not a plain move \(([^\r\n]*)\)\)")
LEASE_KEPT = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn: the open targeting of soldier \d+ stays through the grant to player 1")


def lease_close_problems(text: str) -> list[str]:
    """On the host, the targeting its player left open (@lookshot) stayed open through the grant to player 1 (a plain
    move of his would not close it: test_shared_picker) and closed when his frames, a shot, arrived: after the grant,
    and before the replay showed them. Break: the targeting stays open under a shot's visualization, whose look-at
    cameras the targeting camera outranks (run 20261207-001204-test_shared_camera-7og866bk: the look-only input came on
    under the raised HUD, and the targeting closed 0.61 s after the grant, or never in a lease with no action)."""
    shown = LEASE_SHOWN.search(text)
    grant = LEASE_GRANT.search(text, shown.end()) if shown else None
    if not grant:
        return [f"A: no grant to player 1 after an open targeting (targeting shown: {bool(shown)})"]
    kept, closed = LEASE_KEPT.search(text, shown.end()), LEASE_CLOSED.search(text, grant.end())
    if kept and closed and "StandardShot" in closed.group(2):
        return []
    return [f"A: the targeting stayed through the grant at {kept.group(1) if kept else 'no time'}, closed at "
            f"{closed.group(1) if closed else 'no time'} ({closed.group(2) if closed else 'no frames'}; grant at {grant.group(1)})"]


def reveal_problems(logs: dict[str, str], keys: str, count: int) -> list[str]:
    """Each copy (keys: its log keys) built at least COUNT alien reveals (@actionwatch logs an instance line for each
    reveal action)."""
    return [f"{key}: {n} reveal actions, fewer than {count}" for key in keys
            if (n := logs.get(key, "").count("actionwatch instance X2Action_RevealAIBegin (")) < count]


def holder_reveal_problems(text: str) -> list[str]:
    """On Bob's machine an alien reveal comes after his kept action goes out and before he returns the token: the reveal
    comes in his action."""
    kept = text.find("kept action re-issued:")
    reveal = text.find("actionwatch instance X2Action_RevealAIBegin (", kept)
    returned = text.find("token returned (acted), grant", kept)
    return [] if 0 <= kept < reveal < returned else [
        f"B: no reveal in Bob's action (kept action at {kept}, reveal at {reveal}, token returned at {returned})"]


def move_reveal_problems(text: str) -> list[str]:
    """On Ann's machine an alien reveal comes after her move and before the @waitshared after it ends: the reveal comes in
    her move. The step line after the move is no bound: it comes after the step pause (0.3 s), and the reveal's matinee
    began 0.20 to 0.38 s after the move in five runs (0.38 s in run 20261210-020324-test_shared_camera-cf2hziz7)."""
    move = re.search(r"CoopShared: clickmove unit=\d+ returned=true ", text)
    if not move:
        return ["A: no move of Ann's soldier"]
    shown = text.find("CoopHarness: wait SharedFree met", move.end())
    reveal = text.find("actionwatch instance X2Action_RevealAIBegin (", move.end())
    return [] if 0 <= reveal < shown else [f"A: no reveal in Ann's move (reveal at {reveal}, move shown at {shown})"]


def shot_reveal_problems(text: str) -> list[str]:
    """On Ann's machine an alien reveal comes after her shot: the reveal comes in her shot."""
    shot = text.find("CoopContent: shoot unit=")
    reveal = text.find("actionwatch instance X2Action_RevealAIBegin (", shot)
    return [] if 0 <= shot < reveal else [f"A: no reveal after Ann's shot (shot at {shot}, reveal at {reveal})"]


QUERY = re.compile(r"\[(\d+\.\d+)\] CoopHarness: event RemoteCommand cmd=CoopShowQuery ")
ANSWER = re.compile(r"\[(\d+\.\d+)\] CoopShared: shown frames up to \d+ \(query \d+\)")


def longest_show(text: str) -> float:
    """The longest time a guest took from the host's first unanswered "CoopShowQuery" to its "CoopShown" answer: its
    replay of the frames the query asks about."""
    events = sorted([(float(t), False) for t in QUERY.findall(text)] + [(float(t), True) for t in ANSWER.findall(text)])
    longest, asked = 0.0, None
    for t, answer in events:
        if not answer and asked is None:
            asked = t
        elif answer and asked is not None:
            longest, asked = max(longest, t - asked), None
    return longest


SHOW_STALL = re.compile(r"shared turn: stopped waiting after (\d+) s for players \[([\d, ]*)\] to show frames up to (\d+) \(([^)]*)\)")


def show_wait_problems(text: str) -> list[str]:
    """The host never stopped waiting for a guest to show the frames: each guest made progress until it showed them
    (CoopSharedTurn logs a wait it gave up on)."""
    stalls = [f"players [{players}] at frames up to {frames} after {seconds} s ({why})"
              for seconds, players, frames, why in SHOW_STALL.findall(text)]
    return [f"A: show waits given up: {stalls}"] if stalls else []


ALIENS_END = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn ends")
TURN_BEGIN_LINE = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn begins: initiative")
ALIEN_STREAMED = "CoopShared: shared turn: streamed the aliens' frames up to"
SHOWN_AFTER = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn: every watching guest has shown frames up to (\d+) after (\d+) s")
SYNC_AT_BEGIN = re.compile(r"CoopShared: shared turn: frames up to (\d+) sent to")
LAST_SHOWN = re.compile(r"CoopShared: shared turn: every watching guest has shown frames up to (\d+) after")
LONG_ALIEN_TURN = 5       # an aliens' turn of this many seconds has frames to stream whatever the aliens did
EMPTY_ALIEN_FRAMES = 40   # frames a round's end and begin make with no alien action in them
MAX_FIRST_SHOW = 3        # the first show wait of an XCOM turn after the aliens', seconds: it waits for the last action only


def alien_turns(text: str) -> list[tuple[float, float, int, int]]:
    """The aliens' turns of a host log: (start, end, begin, end of its log text), from "shared turn ends" to the next
    "shared turn begins". A turn the mission's end cut short has no next begin and is left out."""
    turns = []
    for ends in ALIENS_END.finditer(text):
        begins = TURN_BEGIN_LINE.search(text, ends.end())
        if begins:
            turns.append((float(ends.group(1)), float(begins.group(1)), ends.start(), begins.start()))
    return turns


def alien_stream_problems(text: str, first_show_limit: int | None = MAX_FIRST_SHOW) -> list[str]:
    """Host log: each aliens' turn went to the guests while it ran. Between "shared turn ends" and the next "shared turn
    begins" the host streamed the aliens' frames (CoopSharedTurn.AlienStreamDue), unless the turn was shorter than
    LONG_ALIEN_TURN seconds and made no frames beyond a round's own (EMPTY_ALIEN_FRAMES). The first show wait after the
    XCOM turn begins lasted at most `first_show_limit` seconds: the guest had shown the aliens' turn by then (None:
    printed, not checked). Breaks: no aliens' stream (the guest replays the turn after it, 14 s in the live game's first
    aliens' turn)."""
    problems = []
    for start, end, at, begin_at in alien_turns(text):
        streamed = text.count(ALIEN_STREAMED, at, begin_at)
        sync = SYNC_AT_BEGIN.search(text, begin_at, begin_at + 20000)
        shown = LAST_SHOWN.findall(text, 0, at)
        made = (int(sync.group(1)) - int(shown[-1])) if sync and shown else 0
        if not streamed and (end - start >= LONG_ALIEN_TURN or made > EMPTY_ALIEN_FRAMES):
            problems.append(f"A: the aliens' turn at {start:.1f}-{end:.1f} s streamed no frames to the guests "
                            f"({end - start:.1f} s long, {made} frames sent after it)")
        wait = SHOWN_AFTER.search(text, begin_at)
        if wait is None:
            problems.append(f"A: no show wait after the aliens' turn that ended at {end:.1f} s")
        elif first_show_limit is None:
            print(f"A: the guest showed the aliens' turn that ended at {end:.1f} s {wait.group(3)} s after the XCOM turn "
                  f"began")
        elif int(wait.group(3)) > first_show_limit:
            problems.append(f"A: the guest showed the aliens' turn that ended at {end:.1f} s only {wait.group(3)} s after the "
                            f"XCOM turn began (limit {first_show_limit} s)")
    return problems


def alien_guest_problems(a: str, guests: int) -> list[str]:
    """Every send of the aliens' frames went to `guests` guests (one send reaches every connected guest)."""
    sent = re.findall(r"shared turn: streamed the aliens' frames up to \d+ to (\d+) guests", a)
    return [f"A: the aliens' frames went to {n} guests, not {guests}" for n in sorted(set(sent)) if int(n) != guests]


WAITALIEN = re.compile(r"\[(\d+\.\d+)\] CoopShared: waitalien: the aliens' turn is here at frame (\d+)")
ACTION_SEEN = re.compile(r"\[(\d+\.\d+)\] CoopContent: actionwatch instance (X2Action_\w+) \(")
REVEAL_SEEN = "CoopContent: actionwatch instance X2Action_RevealAIBegin ("
LANDED_SEEN = re.compile(r"CoopContent: dropunit: the hidden unit (\d+) was seen as it landed")
MIN_ALIEN_LEAD = 3        # seconds a guest knows of the aliens' turn before the host's XCOM turn asks it to show it
LONG_ALIEN_LEAD = 8       # an aliens' turn of this many seconds on the host gives a guest that lead


def alien_lead_problems(a: str, b: str) -> list[str]:
    """Guest B (@waitalien: its history holds the aliens' turn's first frame) had the aliens' turn at least MIN_ALIEN_LEAD
    seconds before its first "CoopShowQuery" of the next XCOM turn, when that turn lasted LONG_ALIEN_LEAD seconds or more
    on the host A (one clock, B's), and its @actionwatch saw a pod's reveal and three other actions in that time. The
    reveal is a hidden pod's that walks into sight while the aliens act; the Chosen's reveal plays in XCOM's turn 1,
    before B's @actionwatch starts. When B saw no reveal, the problem counts the reveals of the host's aliens' turn and
    names the hidden units the game saw as they landed: those revealed themselves in XCOM's turn (run
    20261208-183015-test_shared_alien_stream-igk37pnd). Break: the host sends the aliens' turn after it ends, so B holds
    it only with the XCOM turn's first send."""
    turns = alien_turns(a)
    if not turns:
        return ["A: no aliens' turn"]
    start, end, at, begin_at = turns[0]
    met = WAITALIEN.search(b)
    if met is None:
        return ["B: @waitalien never met"]
    since = float(met.group(1))
    queries = [t for t in (float(q) for q in QUERY.findall(b)) if t > since]
    if not queries:
        return ["B: no show query after the aliens' turn came"]
    problems = []
    if end - start >= LONG_ALIEN_LEAD and queries[0] - since < MIN_ALIEN_LEAD:
        problems.append(f"B: the aliens' turn ({end - start:.1f} s on the host) came {queries[0] - since:.1f} s before the "
                        f"XCOM turn's show query, below {MIN_ALIEN_LEAD} s")
    seen = [name for t, name in ACTION_SEEN.findall(b) if since <= float(t) <= queries[0]]
    if "X2Action_RevealAIBegin" not in seen or len(seen) < 4:
        problems.append(f"B: its @actionwatch saw {len(seen)} actions while the aliens acted, a pod's reveal among them: "
                        f"{'X2Action_RevealAIBegin' in seen} (reveals in the host's aliens' turn: {a.count(REVEAL_SEEN, at, begin_at)}; "
                        f"hidden units seen as they landed: {LANDED_SEEN.findall(a, 0, at) or 'none'})")
    return problems


HOST_COMMIT = "CoopShared: commit allowed: player 0 "
HOST_STREAMED = "CoopShared: shared turn: streamed frames up to"
HOST_RETURN = "CoopShared: shared turn: player 0 returns the token (acted)"
GRANT_TO_GUEST = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn: token granted to player 1 \(grant (\d+)\)")
PARTIAL_RECEIVED = re.compile(r"\[(\d+\.\d+)\] CoopHandoff: partial history received")
# the shortest action of a guest in the kept runs is a 2-tile move, which takes 1.23-1.30 s to play on the guest; the
# first chain of a streamed action leaves the guest 0.13-0.16 s after the commit and lands on the host 0.14-0.40 s later,
# so its lead before the return was 0.69 s at the least; frames sent only with the return come 0.02-0.13 s before it
STREAM_LEAD_SECONDS = 0.4


def stream_problems(text: str, arrival: bool = True) -> list[str]:
    """A's log shows the frames of each action streamed while it was played. Host: after each "commit allowed: player 0"
    the host sent frames before it returned the token. Guest (arrival): of each grant to player 1, the first partial
    history reached the host at least STREAM_LEAD_SECONDS before the guest returned the token (the guest sent no frame
    when it had none); over a link with lag the guest's side measures it instead (guest_stream_problems). Breaks: the
    host sends its frames at the decision point only; the guest sends them with its return only."""
    problems = []
    start = 0
    while (commit := text.find(HOST_COMMIT, start)) >= 0:
        ret = text.find(HOST_RETURN, commit)
        if ret < 0:
            problems.append(f"A: no return of the token after the host's action at {commit}")
            break
        if HOST_STREAMED not in text[commit:ret]:
            problems.append(f"A: the host streamed no frames between its action at {commit} and its return at {ret}")
        start = ret
    for grant in GRANT_TO_GUEST.finditer(text) if arrival else ():
        ret = re.search(rf"\[(\d+\.\d+)\] CoopShared: shared turn: player 1 returns the token \(grant {grant.group(2)}\)",
                        text[grant.end():])
        if ret is None:
            continue
        end = grant.end() + ret.start()
        received = PARTIAL_RECEIVED.search(text, grant.end(), end)
        if received and (lead := float(ret.group(1)) - float(received.group(1))) < STREAM_LEAD_SECONDS:
            problems.append(f"A: grant {grant.group(2)}: the guest's frames came {lead:.2f} s before its return, "
                            f"below {STREAM_LEAD_SECONDS} s")
    return problems


GUEST_GRANT = re.compile(r"\[(\d+\.\d+)\] CoopShared: token granted \(grant (\d+)\)")
GUEST_SENT = re.compile(r"\[(\d+\.\d+)\] CoopShared: shared turn: streamed frames up to \d+ to the host")


def guest_stream_problems(text: str) -> list[str]:
    """Over a link with lag the host gets a guest's frames a round trip or more after they left, and the guest returns
    the token once the host acks them, so B's log measures the lead: of each grant, the first frames left B at least
    STREAM_LEAD_SECONDS before B returned the token. Break: the guest sends its frames with its return only."""
    problems = []
    for grant in GUEST_GRANT.finditer(text):
        ret = re.search(rf"\[(\d+\.\d+)\] CoopShared: token returned \(acted\), grant {grant.group(2)}\b",
                        text[grant.end():])
        if ret is None:
            continue
        sent = GUEST_SENT.search(text, grant.end(), grant.end() + ret.start())
        if sent and (lead := float(ret.group(1)) - float(sent.group(1))) < STREAM_LEAD_SECONDS:
            problems.append(f"B: grant {grant.group(2)}: its frames left {lead:.2f} s before its return, "
                            f"below {STREAM_LEAD_SECONDS} s")
    return problems


def drop_stream_problems(text: str) -> list[str]:
    """The host received a partial history of the guest that held the token before it noticed the guest left."""
    grant, left = text.find("shared turn: token granted to player 1"), text.find("shared turn: player 1 left holding the token")
    if grant < 0 or left < grant:
        return [f"A: no grant to player 1 ({grant}) before its leaving holding the token ({left})"]
    if "CoopHandoff: partial history received" not in text[grant:left]:
        return ["A: the host received no frames of player 1 between its grant and its leaving"]
    return []


# CoopPresence's lines of a feed entry a copy sent and of a notice of another player's ability it showed, with their
# log seconds
FEED_SENT = re.compile(r"^\[(\d+\.\d+)\] CoopPresence: feed sent: ", re.M)
NOTICE_SHOWN = re.compile(r"^\[(\d+\.\d+)\] CoopPresence: notice shown: ", re.M)


def feed_problems(key: str, text: str, count: int) -> list[str]:
    """The copy sent COUNT feed entries and showed COUNT notices, one per ability its own player and the other player
    used. Break: the feed counts the interrupt step of an ability that reactions can interrupt, and sends each shot
    twice (run 20261207-180704-test_shared_turn-_z7mrr5_)."""
    sent, shown = FEED_SENT.findall(text), NOTICE_SHOWN.findall(text)
    return ([f"{key}: feed entries sent at {sent}, not {count}"] if len(sent) != count else []) + (
        [f"{key}: notices shown at {shown}, not {count}"] if len(shown) != count else [])


def banner_problems(key: str, text: str) -> list[str]:
    """The first SHARED TURN banner comes with the first shared turn, not before it. Break: the banner shows at the XCom
    player's initiative entry, 8 s before the turn begins (run 20261207-180704-test_shared_turn-_z7mrr5_)."""
    banner = re.search(r"^\[(\d+\.\d+)\] CoopBanner: turn banner: SHARED TURN", text, re.M)
    begins = re.search(r"^\[(\d+\.\d+)\] CoopShared: " + TURN_BEGINS, text, re.M)
    if banner is None or begins is None:
        return [f"{key}: no SHARED TURN banner ({banner is not None}) or no shared turn ({begins is not None})"]
    return [f"{key}: the banner at {banner.group(1)} came before the shared turn at {begins.group(1)}"] \
        if banner.start() < begins.start() else []


# the banner's lines (CoopTurnBanner.Show, OverlayIn) and the one that takes it down for the enemies' turn
BANNER_SHARED = re.compile(r"^\[(\d+\.\d+)\] CoopBanner: turn banner: SHARED TURN", re.M)
BANNER_SOUND = re.compile(r"^\[(\d+\.\d+)\] CoopBanner: turn banner sound: ", re.M)
ENEMY_TURN_BANNER = "CoopBanner: turn banner: (hidden: enemy turn)"


TROOPER_DROP = re.compile(r"CoopContent: dropunit AdvTrooperM1 team=\S+ unit=(\d+) .* tile=(\S+)")


def stacked_drop_problems(text: str) -> list[str]:
    """On the host, the third trooper (dropped 6 tiles out, "seen") stands on a tile of its own, not on the second's, who
    is alive then (the overwatch trooper). Break: seen drops take an occupied tile; the third trooper stood on the
    second's in 12 of 12 runs up to run 20261210-083747-test_shared_turn-dgfzl0lf (tiles 22,7,1 and 22,7,1)."""
    drops = TROOPER_DROP.findall(text)
    if len(drops) < 3:
        return [f"A: {len(drops)} trooper drops, not 3"]
    (second, tile2), (third, tile3) = drops[1], drops[2]
    return [f"A: trooper {third} dropped on trooper {second}'s tile {tile3}"] if tile2 == tile3 else []


def first_turn_banner_problems(key: str, text: str) -> list[str]:
    """In the mission's first turn, up to the enemies' turn, the copy shows one SHARED TURN banner with one sound. Break:
    a guest shows the host's banner while it still loads the mission, and again when the host answers its watching (run
    20261207-224045-test_clips_shared_turn-w2jfwfnb: banners at 73.42 and 78.77, sounds at 76.60 and 78.77)."""
    end = text.find(ENEMY_TURN_BANNER)
    first = text if end < 0 else text[:end]
    shown, sounds = BANNER_SHARED.findall(first), BANNER_SOUND.findall(first)
    return ([f"{key}: SHARED TURN banners of the first turn at {shown}, not one"] if len(shown) != 1 else []) + (
        [f"{key}: banner sounds of the first turn at {sounds}, not one"] if len(sounds) != 1 else [])


# the counter's words for the sync, the show and the players still to finish before v0.2.10's quick wins
OLD_COUNTER_WORDS = ["turn counter: SHARED TURN / syncing /", "turn counter: SHARED TURN / watching /",
                     "turn counter: SHARED TURN / to finish /"]
# the host's turn counter lines (CoopTurnCounter.Apply): label, line and dial
COUNTER_LINE = re.compile(r"^\[(\d+\.\d+)\] CoopBanner: turn counter: SHARED TURN / (.*?) / ", re.M)


def lost_contact_problems(text: str, guest: str) -> list[str]:
    """From the close of the connection of the guest who holds the token to the host's take-back of the turn ("left
    holding the token"), the host's counter says that the guest lost contact, and never that it acts. Break: the counter
    keeps the guest acting until the roll call ends (5.4 s in run 20261207-112724-test_shared_holder_drop-k6t2hkoq)."""
    closed, back = text.find("CoopRole: a connection closed: roll call"), text.find("left holding the token")
    if closed < 0 or back < closed:
        return [f"A: no closed connection ({closed}) before the take-back of the turn ({back})"]
    lines = COUNTER_LINE.findall(text, closed, back)
    return ([] if any(line == f"{guest} lost contact" for _, line in lines) else
            [f"A: no counter line '{guest} lost contact' between the close and the take-back: {lines}"]) + [
        f"A: counter line {line!r} at {at} after the close" for at, line in lines if line.startswith(guest + " is acting")]


def away_ready_problems(text: str) -> list[str]:
    """With Bob away, Ann's End Turn ended the XCOM turn: Bob counted as ready. Nobody moved his soldiers until Ann
    pressed Take over now in the next turn."""
    away = text.find("shared turn: player 1 is away: counted as ready, its soldiers hold position for it")
    ended = text.find(ALL_READY, max(away, 0))
    taken = text.find("Take over now pressed")
    if away < 0 or ended < 0 or taken < ended:
        return [f"A: Bob away at {away}, the turn ended at {ended}, Take over now at {taken}"]
    moved = re.search(r"move unit=\d+ owner=1 ", text[:taken])
    return [f"A: a soldier of Bob's moved before Take over now: {moved.group(0)}"] if moved else []


def relay_problems(text: str) -> list[str]:
    """3-4 players: the host relayed the history to the guests once per lease of player 1, after the guest returned the
    token, and not while it held it. Break: the host relays each partial history of the holder as it arrives."""
    problems = []
    for grant in GRANT_TO_GUEST.finditer(text):
        ret = re.search(rf"CoopShared: shared turn: player 1 returns the token \(grant {grant.group(2)}\)", text[grant.end():])
        if ret is None:
            problems.append(f"A: no return of the token of grant {grant.group(2)}")
            continue
        end = grant.end() + ret.end()
        following = GRANT.search(text, end)
        during = text.count("CoopHandoff: relayed the history", grant.end(), end)
        after = text.count("CoopHandoff: relayed the history", end, following.start() if following else len(text))
        if during:
            problems.append(f"A: grant {grant.group(2)}: the host relayed the history {during} times while player 1 held the token")
        if not after:
            problems.append(f"A: grant {grant.group(2)}: the host relayed no history after player 1 returned the token")
    return problems


def panel_problems(key: str, text: str) -> list[str]:
    """Once the copy has acted, a hand-over to watching keeps its soldier panel (@panelwatch logs each change)."""
    start = text.find("CoopPanels: panels: watching=false soldier=true")
    if start < 0:
        return [f"{key}: no panel line of its own turn (@panelwatch)"]
    hidden = re.findall(r"\[(\d+\.\d+)\] CoopPanels: panels: watching=true soldier=false", text[start:])
    return [f"{key}: the soldier panel hid while watching at {hidden}"] if hidden else []


COUNTER_SHARED = r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: SHARED TURN / .+ / [12]"


def test_shared_turn(play):
    run_shared_turn(play)


def run_shared_turn(play, film=None, after=lambda result: [], squad=SQUAD6, lagged=False, pad_kb=0,
                    first_show_limit: int | None = MAX_FIRST_SHOW, **view):
    # The scenario of test_shared_turn. `film` (tests/test_clips.py's Films) makes Bob's copy film the turn's start, his
    # kept shot and the ready marks; `view` are Scenario's options for the shots (PLAYER_VIEW); `after` returns the
    # problems of what the caller makes of the run; `squad` are the host's steps that pick the squad and spawn the mission
    # (the clip pins the mission's map); `lagged`: the run's link has lag, so the guest's side measures how early its
    # frames left (guest_stream_problems), not the host's; `pad_kb`: Bob adds a frame of that many KB (@padframe) once
    # he holds the token for his last move, so that move's frames go out as one larger stream; `first_show_limit`:
    # alien_stream_problems's.
    # One XCOM turn of Ann (host) and Bob, three soldiers each. The token goes host, Bob, host, Bob:
    # 1. Ann drops a trooper 4 tiles out and shoots at it (the squad's concealment breaks); a second trooper dropped
    #    6 tiles out goes on overwatch (no token: it is an alien's). Both drops are "seen": a tile where a soldier of
    #    each player has the trooper as a target. Plain drops left no soldier a shot (run
    #    20261202-032517-test_shared_turn-cugentur: lookshot found no shooter) and no tile the second trooper sees
    #    within reach (run 20261202-031254-test_shared_turn-zv0z4_ks: clickmove path=0).
    # 2. Bob clicks a move of his first soldier without concealment to the nearest tile the second trooper sees: the
    #    gate keeps the click without marking the soldier as moving, and the move goes out with the token. The overwatch
    #    shot fires on Bob's machine, and both copies hold the same units after it (@ustate). A move next to the trooper
    #    left its sight on some maps (run 20261201-205708-test_shared_turn-ing1yk2o). A Reaper keeps its own
    #    concealment after the squad's breaks, and no overwatch shot targets a concealed unit: Bob's first soldier, a
    #    Reaper, drew no shot (run 20261201-230221-test_shared_turn-eylrza08).
    # 3. Ann moves her last soldier that can still move next to the trooper, Bob moves his last. Her shot in 1. can be
    #    her last soldier's, and it ends that soldier's turn (run 20261209-051445-test_shared_turn-vpk_xjk1: the move
    #    found no path, and Bob took the token Ann's move should have taken).
    # 4. Ann drops a third trooper 6 tiles out, "seen" again, so a soldier of each player has it as a target whatever
    #    the first two did (a dead trooper is no target, and Ann's soldiers had no shot at the survivor in run
    #    20261202-134835-test_shared_turn-fs1z8uic: lookshot found no shooter). Both look at the last soldier of Bob's
    #    and of Ann's that can shoot at an alien: the HUD's targeting shows each soldier's hit chance, the same on both
    #    machines. Each confirms the other player's soldier's shot through the HUD: the gate refuses it with a toast
    #    that the other player moves that soldier.
    # 5. Ann asks for the token and keeps it. Bob confirms a move meanwhile: it shows on both maps (Bob's camera looks
    #    at the soldier before the shot: @move orders it off camera, and in run
    #    20261208-011159-test_shared_turn-kafm0fz1 the shot 0.5 s after the move showed Ann's soldier, and the move's
    #    puck was off screen), and he takes it back with Escape. His shot then waits for the token, and goes off once
    #    Ann's token comes back unused (TokenIdleSeconds). Ann takes the token again; Bob's move meanwhile waits; Ann
    #    moves, so Bob's move is dropped with a notice and the negative cue, and Bob, who holds the token then, moves
    #    again with a soldier that can move.
    # 6. Ann takes the token and presses End Turn: she gives it back at once, and the turn goes on. Bob does the same,
    #    and the host ends the XCOM turn. Both copies see the second turn begin with the same units and campaign.
    # Through the turn, a hand-over to watching keeps each copy's soldier panel (@panelwatch).
    # Normal speed: the stream checks time the frames against the moves' animations, and the normal speed's long
    # animations keep the races of a shared turn in reach (Scenario.normal_speed).
    view["normal_speed"] = True

    def filming(tag: str, label: str, seconds: float) -> list[str]:
        return [film(tag, label, seconds)] if film else []

    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + squad + LAUNCH
        + ["1|@waitmyturn", "0|@panelwatch 1500", "1|@waitloaded 2", "1|@waitshared", "0.5|@shot",
           "1|@dropunit AdvTrooperM1 alien 4 seen", "1|@waitshared", "1|@shoot owner:0", "1|@waitshared",
           "1|@dropunit AdvTrooperM1 alien 6 seen", "1|@useability newest:AdvTrooperM1 Overwatch newest:AdvTrooperM1",
           "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@ustate OverwatchShot alien",
           "1|@moveto mover:owner:0 newest:AdvTrooperM1", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@dropunit AdvTrooperM1 alien 6 seen", "1|@waitshared",
           "1|@lookshot shooter:owner:1", "1|@lookshot shooter:owner:0",
           "1|@lookshot shooter:owner:1 confirm", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@tokenrequest", "1|@waittoken", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@tokenrequest", "1|@waittoken", "1|@sendfp",
           "1|@waitfp 600", "1|@move mover:owner:0 2", "1|@waitshared",
           "1|@waitfp 600", "1|@waitshared", "1|@tokenrequest", "1|@waittoken", "1|@sharedready", "1|@waitshared",
           "1|@sharedstate", "1|@sendfp",
           "1|@waitturn 2", "1|@waitshared", "1|@ustate * any", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST + filming("B", "shared-start", 50)
        + ["1|@waittactical", "1|@waitturn 1", "0|@panelwatch 1500", "1|@waitfp 600", "1|@waitshared", "0.5|@shot",
           "1|@clickmove exposed:owner:1 seenby:newest:AdvTrooperM1", "1|@waitshared", "1|@ustate OverwatchShot alien",
           "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@move newest:owner:1 3", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@lookshot shooter:owner:1", "1|@lookshot shooter:owner:0",
           "1|@lookshot shooter:owner:0 confirm", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600"] + filming("B", "shared-queued", 25) + [
           "1|@move mover:owner:1 2", "0|@lookat mover:owner:1", "1.5|@shot", "1|@inputkey Escape", "1|@shoot owner:1",
           "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@move mover:owner:1 2", "1|@sendfp", "1|@waittoken"]
        + ([f"1|@padframe {pad_kb}"] if pad_kb else []) + ["1|@move mover:owner:1 2",
           "1|@waitshared", "1|@sendfp"] + filming("B", "shared-ready", 20) + [
           "1|@waitfp 600", "1|@tokenrequest", "1|@waittoken", "1|@sharedready",
           "1|@waitturn 2", "1|@waitfp 600", "1|@waitshared", "1|@ustate * any", "1|@histinfo"],
    }, timeout=1800, **view))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": ["turn mode of this mission: shared", TURN_BEGINS,
              "commit allowed: player 0 took the free token: StandardMove",
              "shared turn: player 1 returned the token; the host runs the turn again",
              "shared turn: player 0 returns the token (idle)", "shared turn: player 0 returns the token (acted)",
              "shared turn: player 0 returns the token (ready)", "toast shown: Bob moves this soldier",
              "sound: NegativeSelection2Cue (player 1's soldier)", ALL_READY],
        "B": ["commit held: player 1 waits for the token (holder 0): StandardShot", "token returned (ready), grant",
              "toast shown: Ann moves this soldier", "sound: NegativeSelection2Cue (player 0's soldier)",
              "look-only input on at frame", "turn counter: SHARED TURN / Ann is acting / ",
              "turn counter: SHARED TURN / You're next after Ann / ", INPUT_BACK],
    }, forbid={"A": ["alien=0 lost=", "shared turn: stopped waiting after", "visualization action timed out:", NO_ACTIVE,
                     "toast waits: the notices are not ready: Bob moves this soldier"] + OLD_COUNTER_WORDS,
               "B": ["Accessed None 'PRES'", "visualization action timed out:", NO_ACTIVE, "toast shown: Waiting for",
                     "status line: Shared turn", "toast waits: the notices are not ready: Ann moves this soldier"]
               + OLD_COUNTER_WORDS},
       # the shot at the turn's start: the counter on the mission HUD shows the players the turn waits for
       match={"A": [r"turn banner: SHARED TURN \(player 0\)", r"move unit=\d+ owner=0 .* submitted=true",
                    COUNTER_SHARED],
              "B": [r"turn banner: SHARED TURN \(player 0\)",
                    r"clickmove unit=\d+ returned=true kept=true moving=false", COUNTER_SHARED]},
       also=grant_problems(a) + ready_problems(a) + look_problems(a, b) + kept_problems(b) + cancel_problems(a, b)
       + banner_problems("A", a) + first_turn_banner_problems("B", b)
       + feed_problems("A", a, 1) + feed_problems("B", b, 1)
       + hud_confirm_problems("A", a, r"commit refused: StandardShot of unit \d+ is player 1's soldier, this is player 0")
       + hud_confirm_problems("B", b, r"commit refused: StandardShot of unit \d+ is player 0's soldier, this is player 1")
       + same_units(result.logs, "AB", "OverwatchShot", "alien") + same_units(result.logs, "AB", "*", "any")
       + panel_problems("A", a) + panel_problems("B", b) + show_wait_problems(a) + stream_problems(a, not lagged)
       + stacked_drop_problems(a)
       + (guest_stream_problems(b) if lagged else []) + alien_stream_problems(a, first_show_limit) + after(result))


def presence_problems(a: str, b: str) -> list[str]:
    """Each player saw the other's planned move while the token was free: Ann saw Bob's before the host first granted
    him the token, Bob saw Ann's before he asked for it; and Bob kept seeing Ann's marks while he held the token and
    after his action (two "@waitpresence on" met)."""
    found = []
    bob_move, grant = a.find("marks: Bob move"), next((m.start() for m in GRANT.finditer(a) if m.group(1) == "1"), -1)
    if bob_move < 0 or (grant >= 0 and grant < bob_move):
        found.append(f"A: Bob's planned move showed at {bob_move}, his first grant at {grant}")
    ann_move, asked = b.find("marks: Ann move"), b.find("cmd=@tokenrequest")
    if ann_move < 0 or ann_move > asked:
        found.append(f"B: Ann's planned move showed at {ann_move}, the token request at {asked}")
    if b.count("wait Marks on met") != 2:
        found.append(f"B: Ann's marks showed in {b.count('wait Marks on met')} of the 2 waits while Bob held the token and after")
    return found


# @pathmove: what the player saw of the selected soldier's move as the move button went in, and what came of it
PATHMOVE_PRESS = re.compile(r"pathmove press unit=(\d+) input=(\w+) pathcursor=(\w+) cursor=\w+ path=(\d+)")
PATHMOVE_RESULT = re.compile(r"pathmove result unit=(\d+) confirmed=(\w+) kept=\w+")


def pathmove_problems(key: str, text: str, count: int) -> list[str]:
    """Each of the COUNT @pathmove steps of a copy found the active-unit input, the path cursor shown and a path to the
    cursor before the press, and the press confirmed the move (it went out, or the gate kept it for the token). Break:
    a machine that takes the turn back from watching keeps the input the watch left (Multiplayer_Inactive): the path
    cursor is hidden, the path empty, and the press does nothing (live game 2026-12-06)."""
    presses, results = PATHMOVE_PRESS.findall(text), PATHMOVE_RESULT.findall(text)
    if len(presses) != count or len(results) != count:
        return [f"{key}: {len(presses)} pathmove presses and {len(results)} results, not {count}"]
    return [f"{key}: pathmove of unit {unit}: input {state}, path cursor {shown}, path of {tiles} tiles, confirmed={confirmed}"
            for (unit, state, shown, tiles), (_, confirmed) in zip(presses, results)
            if state != "ActiveUnit_Moving" or shown != "shown" or tiles == "0" or confirmed != "true"]


def test_shared_presence(play):
    # In a shared turn every player sees the others' cursor, selected soldier and planned path through the whole turn,
    # whoever holds the token (live game 2026-12-05: only between a grant and its release, CoopPresence sent by the
    # holder alone). With the token free, Bob plans a move on his machine (look-only input) and Ann sees it; Ann plans
    # one and Bob sees it. Bob takes the token: Ann's marks stay on his screen while he holds it and after his move,
    # while Ann's machine catches up with it.
    # The moves go through the input as a player makes them (@pathmove: the 3D cursor on a tile, the move button):
    # Bob moves with the token he asked for (a grant's take-over), Ann moves, Bob moves with the token free (look-only
    # input: the gate keeps the move and it goes out with the token), and Ann moves again. A machine that takes the
    # turn back from watching keeps its selected soldier, and the game gives the active-unit input only with a new
    # selection: in the live game of 2026-12-06 the host had no path cursor and no move after its guest's action
    # (CoopTacticalController.GiveInputBack). The race goes either way: look-only input came back before the host's
    # take-over in 14 of 151 lab take-overs of Dec 2-6, and then the input was there (run
    # 20261206-230141-test_shared_presence-s1rvz7b_: the give-back at the first take-over, look-only input first at the
    # second), so Ann moves after each of Bob's actions.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@waitpresence move 120", "1|@hovermove owner:0 5 60",
           "1|@signal", "1|@waitsignal 180", "1|@waitshared", "1|@pathmove 3", "1|@waitshared", "1|@signal",
           "1|@waitsignal 180", "1|@waitshared", "1|@pathmove 2", "1|@waitshared", "1|@sharedready", "1|@waitturn 2",
           "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@hovermove owner:1 5 60", "1|@waitsignal 180",
           "1|@waitpresence move 120", "1|@tokenrequest", "1|@waittoken", "1|@waitpresence on 10", "1|@pathmove 4",
           "1|@waitshared", "1|@waitpresence on 10", "1|@signal", "1|@waitsignal 180", "1|@waitshared",
           "1|@pathmove 2", "1|@waitshared", "1|@signal", "1|@sharedready", "1|@waitturn 2", "1|@histinfo"],
    }, timeout=1200))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": ["turn mode of this mission: shared", "commit allowed: player 0 took the free token: StandardMove", ALL_READY],
        "B": ["look-only input on at frame", "commit allowed: player 1 holds the token: StandardMove",
              "commit held: player 1 waits for the token", "kept action re-issued:"],
    }, forbid={"A": [NO_ACTIVE, "pathmove failed:"], "B": ["Accessed None 'PRES'", NO_ACTIVE, "pathmove failed:"]},
       also=presence_problems(a, b) + pathmove_problems("A", a, 2) + pathmove_problems("B", b, 2))


def test_shared_camera(play):
    # A shot that the HUD confirms and the gate keeps or refuses leaves no camera behind. The HUD's confirm commits the
    # targeting and leaves the shooter's targeting camera on the camera stack for the shot's visualization to remove;
    # one left there outranks the look-at cameras of later visualizations, which then never arrive (the run
    # 20261201-203343-test_shared_turn-gxi5cegt hung on Bob, who held the token, in a look-at of his shot).
    # 1. Ann drops a Muton whose group reveals itself when XCOM meets it, 12 to 14 tiles out on a tile that a soldier
    #    of each player sees and can shoot from: the concealed squad sees it, and it is too far to spot the squad. A
    #    trooper dropped 4 tiles out spots the squad at once and reveals itself in the drop (run
    #    20261201-212940-test_shared_camera-uwajqffd); one that only Ann's first soldier saw left Bob with no target
    #    (run 20261201-215151-test_shared_camera-nfd5yai_). Bob's shot killed a trooper (6 HP) in three of five runs,
    #    and a dead unit reveals nothing (run 20261202-043449-test_shared_camera-e2cvf0c5); a Muton survives a shot.
    #    The soldiers that count have no Reaper's Shadow (noshadow), as Bob's shot in 3 needs: in run
    #    20261206-055158-test_shared_camera-_r_5ascr only Bob's Reaper had the Muton as a target, and his @shoot found
    #    no shooter.
    # 2. Bob looks at the shot of one of his soldiers without confirming it, then confirms the shot of Ann's soldier at
    #    the Muton through the HUD: the gate refuses it, and no targeting camera stays on Bob's camera stack
    #    (@cameras). Bob first waits until his machine has the Muton: a harness drop is no action, so @waitshared and
    #    @waitfp passed before the drop's frames came (run 20261201-223559-test_shared_camera-nzmxssqi). The look
    #    closes the HUD's targeting before it selects the next soldier, as Escape does: a selection under the raised
    #    HUD kept the first soldier's targeting, the confirm committed it, and its camera stayed on top of the stack
    #    (run 20261201-230221-test_shared_turn-eylrza08, where Bob then hung as the holder in a look-at of his shot).
    # 3. A soldier of Bob's other than a Reaper shoots the Muton: the shot is kept and goes out with the token. In Bob's
    #    action the squad's concealment breaks and the Muton's group reveals itself; the concealment's look-at camera
    #    and the reveal's wait for their arrival on Bob's machine, the holder's, and on Ann's, who watches. A Reaper's
    #    shot from Shadow may keep the squad's concealment, and the reveal then waits for a later break (run
    #    20261202-032642-test_shared_camera-wdvkwlzl; test_shared_kept_concealment).
    #    Ann meanwhile looks at the shot of one of her soldiers and leaves the HUD's targeting open. As Bob's kept shot
    #    takes the token, her targeting stays open through the grant; it closes when Bob's frames, a shot, arrive,
    #    before the replay shows them (a plain move would not close it: test_shared_picker), and no targeting camera
    #    stays on her camera stack after Bob's action (@cameras). A targeting left open under the shot's
    #    visualization kept its camera above the look-at cameras (run 20261207-001204-test_shared_camera-7og866bk).
    # 4. Ann drops a trooper 10 to 12 tiles out on a tile that no soldier sees, that sees no soldier, and that sees a
    #    tile her last soldier can move to; she moves that soldier to the nearest such tile: the trooper's group
    #    reveals itself in her move, and Bob watches the move and the reveal. A move next to the trooper ended on a roof
    #    out of its sight, and no reveal came (run 20261201-222759-test_shared_camera-hzqh7cch); a trooper dropped on a
    #    tile that saw none of her soldier's tiles left her no move (run 20261202-055119-test_shared_camera-uzu_i2l7).
    #    A watching machine's replay selects each soldier whose move it shows (X2Action_MoveBegin), and the selection
    #    left the reveal's matinee without its camera, so the reveal never ended (the run
    #    20261201-203317-test_shared_turn-edt7imr1 hung on Bob in a reveal in Ann's move).
    #    Both copies show each reveal to its end and hold the same units after it.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@actionwatch 900",
           "1|@dropunit Muton alien 12 scamper seen noshadow", "1|@waitshared", "1|@sendfp",
           "1|@lookshot shooter:owner:0", "1|@waitfp 600", "1|@waitshared", "1|@cameras",
           "1|@dropunit AdvTrooperM1 alien 10 scamper hidden reach:newest:owner:0",
           "1|@waitshared", "1|@clickmove newest:owner:0 seenby:newest:AdvTrooperM1", "1|@waitshared",
           "1|@ustate * any", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@actionwatch 900", "1|@waitfp 600", "1|@waitshared",
           "1|@waitunit shooter:owner:0 120", "1|@lookshot shooter:owner:1", "1|@lookshot shooter:owner:0 confirm",
           "1|@cameras", "1|@waitshared",
           "1|@shoot noshadow:owner:1", "1|@waitshared", "1|@cameras", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@ustate * any", "1|@histinfo"],
    }, timeout=1200))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": ["shared turn: player 1 returned the token; the host runs the turn again",
              "commit allowed: player 0 took the free token: StandardMove", "input: targeting closed for soldier"],
        "B": ["kept action re-issued: ability", "token returned (acted), grant"],
    }, forbid={"A": ["visualization action timed out:", "shared turn: stopped waiting after", NO_ACTIVE],
               "B": ["visualization action timed out:", "Accessed None 'PRES'", NO_ACTIVE]},
       match={"A": [NOSHADOW_DROP]},
       also=camera_problems("A", a) + camera_problems("B", b) + lease_close_problems(a)
       + hud_confirm_problems("B", b, r"commit refused: StandardShot of unit \d+ is player 0's soldier, this is player 1")
       + same_units(result.logs, "AB", "*", "any") + reveal_problems(result.logs, "AB", 2) + holder_reveal_problems(b)
       + move_reveal_problems(a) + show_wait_problems(a))


PICKER_STATE = re.compile(r"CoopShared: pickerstate: open=(\w+) input=(\w+) selected=(\d+)")
INPUT_KEY = re.compile(r"CoopShared: inputkey (\w+): press and release")
INPUT_GATES = re.compile(r"CoopShared: inputkey gates: .*? stack: ([^\r\n]*)")
PICKER_CLOSED = re.compile(r"CoopShared: input: targeting closed for soldier \d+: .*?\(the frames that arrived by (.+?) are not a plain move \((.+?)\)\)")
PICKER_KEPT = re.compile(r"CoopShared: picker kept: frames (\d+) to (\d+) ")
PICKER_FRAMES = re.compile(r"CoopShared: picker frames (\d+) to (\d+): ([^\r\n]*)")


def last_kept_frames(text: str) -> str:
    """The last frames a machine kept its open picker through as plain moves, with what they hold ("picker frames")."""
    kept = PICKER_KEPT.findall(text)
    if not kept:
        return "none"
    named = {(first, last): what for first, last, what in PICKER_FRAMES.findall(text)}
    return f"{kept[-1][0]} to {kept[-1][1]}: {named.get(kept[-1], '?')}"


def picker_problems(a: str, b: str) -> list[str]:
    """The open pickers (the HUD's targeting) of a test_shared_picker run, in the order of its @pickerstate steps; the
    targeting cameras at each @cameras step; the keys each side sent through its input; and the shot the Enter on a
    kept picker confirmed."""
    found = []
    wants = (("A", a, ["true", "false", "false"], ["1", "0", "0"], ["Escape"]),
             ("B", b, ["true", "false", "true", "false", "true", "false", "false"], ["1", "0", "1", "0", "1", "0"],
              ["Escape", "RightClick", "Enter"]))
    for key, text, want, cameras, keys in wants:
        got = [m.group(1) for m in PICKER_STATE.finditer(text)]
        if got != want:
            found.append(f"{key}: open picker at each @pickerstate step: {got}, wanted {want}")
        got = re.findall(r"cameras \(@cameras\)[\s\S]*?targeting cameras: (\d+)", text)
        if got != cameras:
            found.append(f"{key}: targeting cameras at each @cameras step: {got}, wanted {cameras}")
        pressed = INPUT_KEY.findall(text)
        if pressed != keys:
            found.append(f"{key}: keys sent through the input: {pressed}, wanted {keys}")
        for gates in INPUT_GATES.findall(text):
            if "UIRedScreen" in gates:
                found.append(f"{key}: a red screen was on the stack when a key went in: {gates}")
    for key, text, want in (("A", a, "StandardShot"), ("B", b, "")):
        closes = [why for _, why in PICKER_CLOSED.findall(text)]
        if len(closes) != 1 or want not in closes[0]:
            # B's close is for the reveal in Ann's last move; with no reveal her move's frames are plain, and the picker
            # stays (run 20261209-021346-test_shared_picker-dfudzkh_: the trooper was seen as it landed)
            found.append(f"{key}: closes of the picker for frames that are not a plain move: {closes}, wanted one naming "
                         f"{want or 'a frame'}; the last frames it stayed open through: {last_kept_frames(text)}")
    enter = b.find("inputkey Enter: press and release")
    if enter < 0 or "commit allowed: player 1 holds the token: StandardShot" not in b[enter:b.find("CoopHarness: step", enter + 1)]:
        found.append("B: the Enter on the kept picker confirmed no shot (no \"commit allowed ... StandardShot\" before the next step)")
    return found


def test_shared_picker(play):
    # A player's open targeting (the picker) stays open while the other player makes plain moves, closes for any other
    # action (the user, Q123: "plain moves by a partner don't close my open picker; reveals, concealment breaks and
    # shots still close it"), and works as a targeting does: the player's own Escape, right click and Enter reach it
    # through the game's input (@inputkey: XComInputBase.InputEvent, the screen stack, UITacticalHUD.OnUnrealCommand),
    # not through a call of the HUD's functions. A plain move is a StandardMove of an XCom soldier, interrupted or not,
    # with the game's count of it, an alerted enemy's knowledge of the soldier and the kismet frames that show nothing
    # (CoopSharedTurn.FramesPlain; script test PickerPlainMoves); what interrupted it is judged by its own frames: an
    # alerted enemy that sees the soldier at a tile interrupts the move with a frame that shows nothing (run
    # 20261209-003920-test_shared_picker-2o6y3xjz: "frame 512: an interrupted move" closed Bob's targeting after the
    # squad's concealment broke). Ann drops a Muton 12 tiles out that a soldier of each player can shoot and that
    # never scampers, so a targeting has a target and no move reveals it, and a trooper 10 to 12 tiles out that no
    # soldier sees, for the reveal at the end; both drops come first, as a drop's frames close a targeting too (the
    # unit's addition is no plain move) and a hidden tile that a soldier can still reach is found at the start (run
    # 20261208-080111-test_shared_picker-g2j6fe1v found none after six moves: "dropunit ... tile=none"). The soldier
    # that reveals (newest:owner:0) takes no plain move. A trooper the game sighted as it landed has no reveal left for
    # the end (run 20261209-021346-test_shared_picker-dfudzkh_), so @dropunit ... hidden drops another one, and the run
    # stops at the drop (the wait DropHidden) when none stays hidden.
    # A player's plain moves are of spare:owner:N, the soldier with the lowest ObjectID that can move other than the one
    # @lookshot shooter:owner:N takes, so each player keeps a shot through its moves: a soldier that moved twice has no
    # action point for one (runs 20261209-031130-test_shared_picker-hrrs3vjm and 20261209-033000-...-7tkwr92b: Ann's
    # two moves were of her only soldier with the Muton as a target, and her targeting of 3 found no shooter), and the
    # lowest ObjectID leaves newest:owner:0 to the reveal. A @lookshot that finds no shooter stops the run there.
    # No shot comes before the plain moves: it breaks the squad's concealment, and the next move can then make the
    # alerted Muton take its alert ability (run 20261208-071848-test_shared_picker-_ru30vfc: "frame 464: an interrupted
    # move", OnAlertDataTriggerAlertAbility on Ann's machine), which is no plain frame. Each plain
    # move is quiet (@clickmove SPEC N quiet): from no tile of it does the soldier see a group no soldier has seen, on
    # none does it stand within an enemy's detection distance, and from its end it sees no world narrative. Ann's 3-tile
    # move in run 20261208-181340-test_shared_picker-pp7tc5s0 sighted an enemy group, with the game's first sighting and
    # its look at the group, which a player must see: on Bob's machine "frame 447: an interrupted move" closed his
    # targeting, and the steps after it went wrong. Bob's 2-tile move in run 20261208-233230-test_shared_picker-gq_fjs6p
    # saw a world narrative ("World Narrative Seen", a voice line with a look at it), which closed Ann's targeting; her
    # Escape then opened the pause menu, and the paused game never finished her move.
    # A red screen on top of the stack takes every key (run 20261208-074002-test_shared_picker_diag-m4u5jx1z:
    # UIRedScreen consumes input; the @inputkey of run 20261208-071240-test_shared_picker-losy1zzs went nowhere), so
    # @inputkey closes every red screen right before its key, and the run fails when one still stood on the stack.
    # A guest's rules cache has its units' abilities only after a frame of the host's arrived since its own last action
    # (run 20261208-080551-test_shared_picker-2frfyk8l: @lookshot "no unit matching" right after Bob's own move), so a
    # guest's targeting follows a frame of Ann's.
    # 1. Bob opens a targeting and takes it back with Escape, opens another and takes it back with a right click (no
    #    partner action before them): his targeting camera leaves each time, and his next move completes.
    # 2. Ann opens a targeting; Bob moves a soldier 2 tiles, which takes the token: the host's input stays with the
    #    targeting through the grant (CoopTacticalRuleset.TurnPhase_CoopLeaseOut, CoopReplayMgr.SetInputState) and
    #    through Bob's move. Ann's Escape closes it, her camera leaves, and her next move (3 tiles) completes.
    # 3. Bob opens a targeting; Ann moves a soldier 3 tiles. Bob's machine replays the move with his targeting open: it
    #    stays, and his camera stack holds the targeting camera of his own targeting only. Ann opens a targeting of
    #    her own, and Bob's Enter confirms the shot of his kept targeting (no new one is opened): it asks for the token
    #    and goes out, his shot completes, and no targeting camera stays.
    # 4. Bob's shot is no plain move, so Ann's targeting closes when his frames arrive, before the replay shows them;
    #    none stays on her camera stack. Ann then gives Bob's soldiers their action points again (@refillap owner:1): the
    #    soldier that shot still has its target, and the others may have none (runs 20261208-222420-...-sgm8r37w and
    #    20261208-232415-...-zurpfxoj: Bob's mover and shooter had spent theirs, and his third soldier had no standard
    #    shot, so a second Muton's drop found no tile that a soldier of his could shoot). The frame comes before Bob's
    #    targeting, whose close it would be.
    # 5. Bob opens a targeting; Ann moves a soldier to the nearest tile that sees the trooper: the trooper's reveal
    #    comes in the move (the case of test_shared_camera, 4), and Bob's targeting closes. Both copies show each
    #    action to its end.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared",
           "1|@dropunit Muton alien 12 seen noshadow", "1|@waitshared",
           "1|@dropunit AdvTrooperM1 alien 10 scamper hidden reach:newest:owner:0", "1|@waitshared", "1|@sendfp",
           # 1: Bob's two cancels and his move
           "1|@waitsignal 600",
           # 2: Ann's targeting through Bob's move, her Escape and move
           "1|@lookshot shooter:owner:0", "1|@signal",
           "1|@waitsignal 600", "1|@waitshared", "1|@pickerstate", "1|@cameras", "1|@inputkey Escape",
           "1|@pickerstate", "1|@cameras", "1|@clickmove spare:owner:0 3 quiet", "1|@waitshared", "1|@signal",
           # 3: Ann's plain move under Bob's targeting, then her own targeting; his Enter shoots
           "1|@waitsignal 600", "1|@clickmove spare:owner:0 3 quiet", "1|@waitshared", "1|@lookshot shooter:owner:0", "1|@signal",
           # 4: his shot closes hers; Bob's soldiers get their action points again
           "1|@waitsignal 600", "1|@waitshared", "1|@pickerstate", "1|@cameras", "1|@refillap owner:1",
           "1|@waitshared", "1|@signal",
           # 5: the reveal
           "1|@waitsignal 600", "1|@clickmove newest:owner:0 seenby:newest:AdvTrooperM1", "1|@waitshared", "1|@signal",
           "1|@ustate * any", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitfp 600", "1|@waitshared", "1|@waitunit shooter:owner:1 120",
           "1|@waitunit newest:AdvTrooperM1 60",
           # 1
           "1|@lookshot shooter:owner:1", "1|@pickerstate", "1|@cameras", "1|@inputkey Escape",
           "1|@pickerstate", "1|@cameras",
           "1|@lookshot shooter:owner:1", "1|@pickerstate", "1|@cameras", "1|@inputkey RightClick",
           "1|@pickerstate", "1|@cameras", "1|@clickmove spare:owner:1 2 quiet", "1|@waitshared", "1|@signal",
           # 2
           "1|@waitsignal 600", "1|@clickmove spare:owner:1 2 quiet", "1|@waitshared", "1|@signal",
           # 3
           "1|@waitsignal 600", "1|@lookshot shooter:owner:1", "1|@signal",
           "1|@waitsignal 600", "1|@waitshared", "1|@pickerstate", "1|@cameras", "1|@inputkey Enter",
           "1|@waitshared", "1|@pickerstate", "1|@cameras", "1|@signal",
           # 5
           "1|@waitsignal 600", "1|@waitshared", "1|@waitunit shooter:owner:1 120", "1|@lookshot shooter:owner:1",
           "1|@signal",
           "1|@waitsignal 600", "1|@waitshared", "1|@pickerstate",
           "1|@ustate * any", "1|@waitfp 600", "1|@histinfo"],
    }, timeout=1800))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": ["shared turn: the open targeting of soldier", "stays through the grant to player 1", "picker kept: frames"],
        "B": ["picker kept: frames", "token returned (acted), grant"],
    }, forbid={"A": ["visualization action timed out:", "shared turn: stopped waiting after", NO_ACTIVE, "clickmove quiet: no quiet tile",
                     "clickmove failed:"],
               "B": ["visualization action timed out:", "Accessed None 'PRES'", NO_ACTIVE, "clickmove quiet: no quiet tile",
                     "clickmove failed:"]},
       also=picker_problems(a, b) + same_units(result.logs, "AB", "*", "any") + show_wait_problems(a))



def test_shared_kept_concealment(play):
    # An attack that keeps the squad's concealment alerts its target, whose group queues its scamper; the scamper waits
    # until the squad's concealment breaks, and the game lets the player act meanwhile. Bob's shot from a Reaper's
    # Shadow did so: his turn never came to a decision point, he kept the token, and the host's recall did not free it
    # (run 20261202-032642-test_shared_camera-wdvkwlzl). Ann conceals the squad and drops a Muton that a soldier of each
    # player sees, one of Ann's without a Reaper's Shadow, whose shot breaks the concealment (as in test_shared_camera).
    # Bob takes the token, and his soldier's attack alerts the Muton while the squad stays concealed
    # (@keptalert). Bob does nothing more: the token goes back to the host after TokenIdleSeconds (15), and Bob drops
    # the queued scamper as he watches again. The host queues the Muton's pending scamper as it takes the turn back.
    # Ann's shot breaks the squad's concealment, and the Muton's group reveals itself in her shot on both machines.
    # Ann hosts from the pause menu's Co-op item and switches the Mission turns spinner in the hosting dialog (the right
    # arrow) from per-player turns (@turnmode perplayer: shared turns are the default), after the alerts are closed
    # (@shot): the mission she launches runs shared turns. Bob's game logs the mode the host sent.
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + OPENING_ALERTS
        + ["1|@port {port}", PER_PLAYER] + HOST_FROM_PAUSE + ["1|@input RIGHT", "2|@shot",
           "1|@closescreen CoopHostScreen", "1|@waitconn", "1|@waitloaded 1"] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@actionwatch 900", "1|@conceal", "1|@waitshared",
           "1|@dropunit Muton alien 12 scamper seen noshadow", "1|@waitshared", "1|@sendfp", "1|@waitfp 600",
           "1|@waitshared 300", "1|@sharedstate", "1|@shoot noshadow:owner:0", "1|@waitshared", "1|@ustate * any",
           "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@actionwatch 900", "1|@waitfp 600", "1|@waitshared",
           "1|@waitunit newest:Muton 120", "1|@tokenrequest", "1|@waittoken", "1|@keptalert newest:Muton owner:1",
           "1|@sharedstate", "1|@waitshared 300", "1|@sendfp", "1|@waitfp 600", "1|@waitshared", "1|@ustate * any",
           "1|@histinfo"],
    }, timeout=1500))
    a = result.logs.get("A", "")
    print(f"screenshots: {result.shots}")
    result.check({
        "A": ["gallery: input RIGHT x1 over CoopHostScreen", "shot: drawn CoopHostTurns on CoopHostScreen: Mission turns < Shared >",
              "host dialog: mission turns Shared", "turn mode of this mission: shared", TURN_BEGINS,
              "shared turn: player 1 returned the token; the host runs the turn again"],
        "B": ["mission loading: turn mode Shared", "watching: dropped 1 queued behaviour trees"],
    }, forbid={"A": ["visualization action timed out:", "shared turn: stopped waiting after", NO_ACTIVE],
               "B": ["visualization action timed out:", "Accessed None 'PRES'", NO_ACTIVE]},
       match={"A": [r"pending scamper of group \d+ \(alerted by unit \d+\): queued units \[ \d+ \], left out \[ \], concealment wait=true",
                    NOSHADOW_DROP],
              "B": [r"keptalert: unit \d+ alerted by unit \d+ queued=1 concealmentwait=true squadconcealed=true",
                    r"token returned \((acted|idle)\), grant"]},
       also=shot_reveal_problems(a) + reveal_problems(result.logs, "AB", 1)
       + same_units(result.logs, "AB", "*", "any") + show_wait_problems(a))


# @aimgrenade (CoopPresenceSteps): the targeting opened, the aim read after the cursor stood on the tile, the throw;
# a far tile out of the grenade's arc logs "arc short" and gives way to the next far tile until the arc reaches one or
# none is left
AIM_OPEN = re.compile(r"aimgrenade unit=(\d+) ability=(\w+) range=([\d.-]+) tile=(\S+) from \S+ first=(-?\d+) selected=(\w+) "
                      r"opened=(\w+) raised=(\w+)")
AIM_READ = re.compile(r"aimgrenade aim unit=(\d+) ability=\w+ aimed=(\S+) target=(\S+) cursor=(\S+) at .*? chained=(-?\d+) "
                      r"maxchain=([\d.-]+) off=(\S+) ")
AIM_FAR = re.compile(r"aimgrenade far tile (\S+) for unit (\d+) range ([\d.]+) tiles from first unit (-?\d+): ([\d.]+)")
AIM_THROWN = re.compile(r"aimgrenade thrown unit=(\d+) ability=\w+ tile=([^\s:]+)(?:: ([^\r\n]*))?")
# @viewwatch (CoopViewWatch): the view's centre, its yaw, and whether a timed look at an actor is on the camera stack
VIEW = re.compile(r"CoopView: view: floor=\S+ yaw=-?\d+ first=-?\d+ first-tiles=([\d.]+) lookat-timed=(\w+)")
# @viewaway scrolls the view VIEW_AWAY_TILES from the first unit, or as far as the map's bounds allow when that is less.
# Its step ends the run when the bounds allow under 4 tiles (CoopViewWatch.MIN_AWAY_TILES) or the view ends more than
# a tile short of the distance. VIEW_MIN_TILES is the least a met step leaves: those 4 tiles less the one.
VIEW_AWAY_TILES = 10
VIEW_MIN_TILES = 3


def view_problems(key: str, text: str, start: str, end: str) -> list[str]:
    """The view of copy KEY stays put from the first START after its @viewwatch began to the next END: no "view:" line
    comes in between (a move of half a tile at the view's centre, a turn of a degree, or a timed look at an actor on the
    camera stack, as the mission's start camera adds), the watch still runs at END, and the view's centre before START
    lies VIEW_MIN_TILES tiles or more from the unit the start camera looks at (@viewaway): a jump to that unit moves
    the view by more than the half tile the watch logs."""
    began = text.find("CoopView: view watch begins")
    begin = text.find(start, began) if began >= 0 else -1
    stop = text.find(end, begin) if begin >= 0 else -1
    if stop < 0:
        return [f"{key}: no {start!r} then {end!r} after the view watch began (at {began})"]
    before = list(VIEW.finditer(text, began, begin))
    if not before or float(before[-1].group(1)) < VIEW_MIN_TILES:
        return [f"{key}: the view before {start!r} was not {VIEW_MIN_TILES} tiles from the first unit: "
                f"{before[-1].group(0) if before else 'no view line'}"]
    moved = [m.group(0) for m in VIEW.finditer(text, begin, stop)]
    found = [f"{key}: the view moved between {start!r} and {end!r} (from {before[-1].group(0)}): {moved}"] if moved else []
    if 0 <= text.find("CoopView: view watch ends", begin) < stop:
        found.append(f"{key}: the view watch ended before {end!r}")
    return found


def grenade_problems(a: str, b: str) -> list[str]:
    """Ann's aim of Bob's grenade (a soldier she clicked) is the reference: Bob, who kept that soldier selected through
    his move, aims at the same far tile with the same range, the grenade's aim lands on Ann's target tile, his cursor
    is chained to the thrower, and the thrown grenade goes to that tile. The far tile lies beyond the grenade's range
    from the soldier the mission's start camera chains the cursor to, so a cursor left chained there stops short of
    it. The grenade's arc reaches the far tile both aim at: a throw that falls short beside the thrower raises the
    friendly-fire warning and is never thrown (run 20261207-110538-test_shared_grenade-wwdrbcpi). @aimgrenade far goes
    on to the next far tile while the arc falls short, so a short arc here means no far tile of the thrower was reached."""
    found = []
    opened = {key: AIM_OPEN.search(text) for key, text in (("A", a), ("B", b))}
    read = {key: AIM_READ.search(text) for key, text in (("A", a), ("B", b))}
    for key in "AB":
        if not opened[key] or not read[key]:
            return found + [f"{key}: no grenade aim (opened {bool(opened[key])}, read {bool(read[key])})"]
        if opened[key].group(7) != "true" or opened[key].group(8) != "true":
            found.append(f"{key}: the grenade's targeting did not open: {opened[key].group(0)}")
    unit, ability, rng, tile, first, selected = opened["B"].groups()[:6]
    if opened["A"].groups()[:4] != (unit, ability, rng, tile):
        found.append(f"unit, ability, range, tile: A {opened['A'].groups()[:4]}, B {(unit, ability, rng, tile)}")
    if opened["A"].group(6) != "clicked" or selected != "kept":
        found.append(f"selection: A {opened['A'].group(6)} (expected clicked), B {selected} (expected kept)")
    far = ([None] + list(AIM_FAR.finditer(b)))[-1]
    if first in ("-1", unit) or not far or float(far.group(5)) <= float(rng):
        found.append(f"B: the far tile tells no cursor chained to the first unit {first} from one chained to "
                     f"the thrower {unit}: {far.group(0) if far else 'no far tile'}")
    target_a, target_b = read["A"].group(3), read["B"].group(3)
    if target_b != target_a or target_a == "none":
        found.append(f"target tile: A {target_a}, B {target_b} ({read['B'].group(0)})")
    if read["B"].group(5) != unit:
        found.append(f"B: the cursor is chained to unit {read['B'].group(5)}, not to the thrower {unit}")
    for key in "AB":
        aimed, target, cursor = read[key].group(2, 3, 4)
        if cursor == aimed != target:
            found.append(f"{key}: the grenade's arc ends at {target}, not at the far tile {aimed} the cursor "
                         f"stands on: {read[key].group(0)}")
    thrown = AIM_THROWN.search(b)
    if not thrown or thrown.group(2) != target_a:
        went = (thrown.group(2) + (f" ({thrown.group(3)})" if thrown.group(3) else "")) if thrown else "nowhere"
        found.append(f"B: the grenade went to {went}, A aimed at {target_a}")
    return found


def test_shared_grenade(play):
    # A guest's grenade aim in a shared turn (live game 2026-12-06: "the aim is off, doesn't move where they want it
    # to, and it is shorter"), and the view of a player whose partner takes the token (live game of v0.3.1: the camera
    # jumped to the squad's first soldier and turned at each hand-over). Each hand-over starts a replay
    # (XComMPReplayMgr.StartReplay), whose mission start camera (X2Action_InitCamera) looked at the history's first
    # soldier for 3 s, turned the view to the plot's start yaw and chained the 3D cursor to that soldier; a shared turn
    # keeps the selected soldier while a machine watches, so a grenade's targeting then capped the cursor at its range
    # from that first soldier, not from the thrower. A hand-over starts the replay without that camera
    # (CoopReplayMgr.StartReplay).
    # 0. Ann scrolls her view 10 tiles from the first soldier (@viewaway) and watches it (@viewwatch). Bob asks for the
    #    token and keeps it without an action until it goes back by itself (TokenIdleSeconds); once he holds it he
    #    scrolls his view away too. A scroll reaches only the free camera: the mission's start camera (a timed look at
    #    the first soldier for 3 s, which a guest's mission entry runs) takes none, and when it ends the free camera
    #    centres on the selected soldier (run 20261210-174325-test_shared_grenade-ea_x5jy_: Bob's scroll came 2.7 s
    #    after his mission entry began, and his view stayed 3.14 tiles from the first soldier). So @viewaway scrolls
    #    once no timed look at an actor is on the camera stack and the view stands still. It scrolls as far as the
    #    map's bounds allow when that is under 10 tiles, and ends the run at its step when the view gets no nearer than
    #    a tile short of that distance. Ann's view does not move from the grant to the token's return, and Bob's does
    #    not move from the return to the token being free again (view_problems): no timed look at an actor comes on
    #    either camera stack.
    # 1. Bob selects a soldier of his with a grenade and moves it 5 tiles (the token comes and goes: a replay starts).
    # 2. Ann clicks that soldier and aims its grenade at a floor tile that it reaches with a tile to spare and that
    #    lies beyond the grenade's range from the first soldier, whose blast reaches no soldier of the squad
    #    (@aimgrenade far): the reference. The harness tries such tiles in turn, tiles in other directions from the
    #    thrower before tiles beside the last one, until the grenade's arc reaches one. A blast over a soldier raises
    #    the game's "WARNING: FRIENDLY FIRE" before the throw (run 20261208-004517-test_shared_grenade-jqbcjqq0, where
    #    no far tile was found and the aim fell back to the thrower's own tile). A far tile out of the arc is the base
    #    game's: in run 20261207-110538-test_shared_grenade-wwdrbcpi both copies' arc from 18,14,1 to 11,19,2 (a level
    #    up, Plot_TUN_SubwayExit_Guerilla_TLE) ended at 17,14,1, beside the thrower, and a solo control on that map with
    #    no co-op (one copy, no hosting, no replay, no token; the thrower put on 18,14,1 by the TeleportUnit cheat)
    #    ended at 17,14,1 too (run 20261207-113010-test_grenade_arc_solo-wfqdlq_2, test removed after: it can break
    #    only with a game patch). Tiles in one direction fail together: in run
    #    20261210-184533-test_shared_grenade-xdnayfkw (Plot_SLM_Vehicle_Blvd_Overpass) the arcs from 17,34,1 to six
    #    tiles 7 to 8 tiles north of it ended 1 to 2 tiles from the thrower, at 17,35,1, 16,36,1 or 17,36,1. A single
    #    tile can fail alone: in run 20261210-020658-test_shared_grenade-9bkg02ic the arc to 1,5,1 ended at 1,6,1 and
    #    the next tile, 2,5,1, was reached.
    # 3. Bob, the soldier still selected, aims at the same tile and throws: the aim, his cursor's chain and the throw
    #    match Ann's reference, and both copies hold the same units after the throw. His confirm while he watches
    #    lowers the HUD and asks for the move input, which the replay refuses: it is given back (INPUT_BACK; in run
    #    20261207-225505-test_shared_grenade-prpciwxd the input stayed in the targeting after Bob's kept grenade).
    thrower = "with:ThrowGrenade:owner:1"
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", f"1|@viewaway {VIEW_AWAY_TILES}", "0|@viewwatch 60",
           "1|@signal", "1|@waitsignal 600", "1|@waitshared",
           f"1|@aimgrenade {thrower} far", "1|@signal", "1|@waitsignal 600", "1|@waitshared", "1|@ustate * any",
           "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@waitsignal 600", "1|@tokenrequest", "1|@waittoken",
           f"1|@viewaway {VIEW_AWAY_TILES}", "0|@viewwatch 60", "1|@waitshared",
           f"1|@trysel {thrower}", f"1|@clickmove {thrower} 5",
           "1|@waitshared", "1|@signal", "1|@waitsignal 600", f"1|@aimgrenade {thrower} far confirm", "1|@waitshared",
           "1|@ustate * any", "1|@signal", "1|@histinfo"],
    }, timeout=1200))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": ["turn mode of this mission: shared", "shared turn: player 1 returned the token; the host runs the turn again"],
        "B": ["token returned (idle), grant", "token returned (acted), grant", INPUT_BACK],
    }, forbid={"A": [NO_ACTIVE, "visualization action timed out:"],
               "B": ["Accessed None 'PRES'", NO_ACTIVE, "visualization action timed out:"]},
       also=view_problems("A", a, "CoopHandoff: shared turn: grant", "shared turn: player 1 returned the token")
       + view_problems("B", b, "CoopShared: token returned (idle), grant", "CoopHarness: wait SharedFree met")
       + grenade_problems(a, b) + same_units(result.logs, "AB", "*", "any"))


# test_shared_show_stall's part 1 (the show stall), which test_shared_show_stall_red_screens_off runs alone
STALL_A = ([NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
           + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@hangvis 1 camera", "1|@sendfp",
              "1|@waitshared 150", "1|@move owner:0 2", "1|@waitshared 150", "1|@waitfp 600", "1|@waitshared",
              "1|@ustate StandardMove 1", "1|@histinfo"])
STALL_B = ([NAME_STEP["B"]] + GUEST
           # a blind 45 s: Bob asks while the host waits for his show of Ann's move (test_shared_show_stall's point 2)
           + ["1|@waittactical", "1|@waitturn 1", "1|@waitfp 600", "45|@tokenrequest", "1|@waittoken 300",
              "1|@lookvis owner:1", "1|@move owner:1 2", "1|@waitshared", "1|@ustate StandardMove 1", "1|@sendfp",
              "1|@histinfo"])
LOOK_SHOWN = re.compile(r"lookvis: frame \d+ shown after ([\d.]+) s")


def test_shared_show_stall(play):
    # Two parts in one mission, one after the other (split_parts): the show stall, then the holder hang (the former
    # test_shared_holder_hang). Each part's checks read only its part of the logs; Bob's signal after the first part's
    # last step holds Ann's second part back until the first part's log is cut on both machines.
    # Part 1, show stall: a guest whose replay stops: the host stops waiting for it once it shows no progress for
    # ShownWaitSeconds (30), not after ShownCapSeconds (300).
    # 1. Ann submits a frame whose visualization hangs on Bob's machine (@hangvis): Bob's replay reports a hung action
    #    at the same frame, and the host goes on after 30 s without progress (under 60 s in all; the cap's own line,
    #    "(the limit of", does not come); Ann moves. The hung action first puts a camera with no end of its own on one
    #    of Bob's soldiers, as the hidden-movement indicator does (@hangvis 1 camera).
    # 2. Bob then asks for the token: his takeover finishes the hung action and takes its camera off the stack, and the
    #    look at one of his soldiers that he shows next (@lookvis, the hidden-movement indicator's look) ends once its
    #    camera arrives; he moves, and both copies hold the same units. A camera left on the stack outranks the look's
    #    and the look waits for good: the host's visualizer stayed busy after a takeover that way (run
    #    20261207-045240-test_evac_rejoin-o4jvqtks). Bob asks after a blind 45 s, as he always did: his request comes
    #    while the host waits for his show of Ann's move (a second stall in the runs), and the host grants it as that
    #    wait ends. A signal from Ann after her move would not change the timing, and one after the move's @waitshared
    #    would put the request after the second stall, so the delay stays.
    # Part 2, holder hang (from test_shared_holder_hang): a guest whose visualization hangs while it holds the token.
    # 3. Bob takes the token and submits a frame whose visualization hangs on his machine (@hangvis): the host recalls
    #    the token after LeaseLimitSeconds (45 here, @sharedlimits lease), Bob finishes the hung action (a
    #    CoopHangAction among the recall's finished actions) and returns the token with its frames, and the turn goes
    #    on.
    # 4. After the recall Bob asks for the token again and moves, and both copies hold the same units. The host shows
    #    no stall in this part (show_wait_problems).
    result = play(Scenario({
        "A": STALL_A
        + [NEXT_PART, "1|@waitsignal 120", "1|@sharedlimits lease 45", "1|@waitshared", "1|@sendfp", "1|@waitfp 900",
           "1|@waitshared", "1|@ustate StandardMove 1", "1|@histinfo"],
        "B": STALL_B
        + [NEXT_PART, "1|@signal", "1|@waitfp 600", "1|@tokenrequest", "1|@waittoken 300", "1|@hangvis 1",
           "1|@waitshared 300", "1|@tokenrequest", "1|@waittoken 300", "1|@move owner:1 2", "1|@waitshared",
           "1|@ustate StandardMove 1", "1|@sendfp", "1|@histinfo"],
    }, timeout=2400))
    stall, holder = split_parts(result.logs, 2)
    waits = [int(s) for s, why in re.findall(r"shared turn: stopped waiting after (\d+) s for players \[1\] to show "
                                             r"frames up to \d+ \((no progress for 30 s)\)", stall.get("A", ""))]
    finished = re.findall(r"the host recalled the token: finished \d+ timed-out visualization action\(s\):(.*)",
                          holder.get("B", ""))
    result.check({"A": [PART_LINE], "B": [PART_LINE]},
                 forbid={"A": [NO_ACTIVE], "B": ["Accessed None 'PRES'", NO_ACTIVE]},
                 also=[f"show stall part: {p}" for p in line_problems(stall, {
                     "A": ["hangvis: frame", "commit allowed: player 0 took the free token: StandardMove"],
                     "B": ["hang visualization built for frame", "hang action runs on frame", "token returned (acted), grant",
                           "hang action holds a camera on unit", "hang action took its camera off the stack",
                           "look visualization built for frame"],
                 }, forbid={"A": ["(the limit of"]}, match={"B": [r"show progress: frame \d+ of \d+ hung=true",
                                                                 r"takeover: finished \d+ timed-out visualization action\(s\)",
                                                                 r"its cameras taken off the stack: CoopHangAction_\d+ on frame",
                                                                 r"lookvis: frame \d+ shown after"]})]
                 + ([] if waits and max(waits) < 60 else [f"show stall part: A: waits given up for Bob after {waits} s, expected under 60 s"])
                 + [f"show stall part: {p}" for p in same_units(stall, "AB", "StandardMove", "1")]
                 + [f"holder hang part: {p}" for p in line_problems(holder, {
                     "A": ["s: the host recalls it (grant", "shared turn: player 1 returned the token; the host runs the turn again"],
                     "B": ["hang action runs on frame", "token recalled by the host (grant", "token returned (recalled), grant",
                           "token returned (acted), grant"],
                 })]
                 + ([] if any("CoopHangAction" in names for names in finished)
                    else [f"holder hang part: B: the recall finished no CoopHangAction: {finished}"])
                 + [f"holder hang part: {p}" for p in same_units(holder, "AB", "StandardMove", "1")
                    + show_wait_problems(holder.get("A", ""))])


def test_shared_show_stall_red_screens_off(play):
    # test_shared_show_stall's part 1 with red screens off, as players' games run (Scenario.red_screens): the engine
    # ends Bob's hung action (@hangvis 1 camera) at its time-out, 10 s (X2Action.TimeoutSeconds), and the mod logs it
    # and takes its camera off the stack (CoopTacticalRuleset.OnActionCompleted). Bob's look at one of his soldiers
    # (@lookvis) then shows at once: 0.49 s in run 20261209-135704-test_shared_show_stall-uxy924_s. With the camera
    # left on the stack the look waited out its own time-out: 10.50 s in runs
    # 20261209-115904-test_shared_show_stall-41l_m1_2 and 20261209-123700-test_shared_show_stall-sbnvk3ss.
    result = play(Scenario({"A": STALL_A, "B": STALL_B}, red_screens=False, timeout=900))
    looks = [float(s) for s in LOOK_SHOWN.findall(result.logs.get("B", ""))]
    result.check({"B": ["hang action holds a camera on unit"]},
                 forbid={"B": ["Accessed None 'PRES'"]},
                 match={"B": [r"visualization action ended at its time-out: CoopHangAction .* after 10 s"]},
                 also=[] if len(looks) == 1 and looks[0] < 2 else [f"B: look shown after {looks} s, expected one under 2 s"])


def domination_problems(a: str, b: str) -> list[str]:
    """The trooper that Bob's soldier dominated went to player 1 on Bob's machine, Ann's machine has it as an XCom
    unit of player 1 (her @unitsnow), and its flag shows Bob's name tag, BOB, on both machines (the flag check of
    UIScreenListener_CoopUnitFlag, up to a second after the trooper changed sides; the @shot at the end shows it)."""
    given = re.search(r"unit (\d+) AdvTrooperM1 goes to player 1 with an ability of unit \d+", b)
    if not given:
        return ["B: no unit went to player 1 with the domination"]
    found = []
    if not re.search(rf"unitnow unit={given.group(1)} owner=1 ", a[a.rfind("unitsnow begin"):]):
        found.append(f"A: unit {given.group(1)} is not an XCom unit of player 1 in its last @unitsnow")
    for tag, text in (("A", a), ("B", b)):
        if not re.search(rf"CoopFlags: flag unit={given.group(1)} owner=1 label=BOB", text):
            found.append(f"{tag}: the flag of the dominated unit {given.group(1)} never got Bob's tag")
    return found


SKULLJACK_CHANCE = re.compile(r"hitchance SKULLJACKAbility source=\d+ target=\d+ AdvTrooperM1 calc=(\S+) coopmp=(\S+) "
                              r"hit=(-?\d+) lancebase=(\d+)")


def skulljack_chance_problems(logs: dict[str, str]) -> list[str]:
    """Each copy's @hitchance of a Skulljack on the dropped ADVENT trooper, a non-officer (the game forces 100 only on
    captains and Codices): the co-op calc, in a game it counts as co-op multiplayer, gives the single-player chance
    (X2AbilityToHitCalc_StasisLance.BASE_CHANCE), where the base calc gives 0 in a multiplayer game."""
    found = []
    for tag in "AB":
        m = SKULLJACK_CHANCE.search(logs.get(tag, ""))
        if not m:
            found.append(f"{tag}: no hitchance line of a Skulljack on the trooper")
            continue
        calc, coopmp, hit, base = m.groups()
        if (calc, coopmp) != ("CoopToHitCalc_StasisLance", "true") or int(hit) != int(base) or int(hit) <= 0:
            found.append(f"{tag}: Skulljack on the trooper: calc={calc} coopmp={coopmp} hit={hit}, expected "
                         f"CoopToHitCalc_StasisLance, coopmp=true and hit={base}")
    return found


def test_shared_hack(play):
    # Two parts in one mission, one after the other (split_parts): the hack and the domination, then the slow aliens'
    # turn (the former test_shared_alien_turn). Each part's checks read only its part of the logs; Bob's signal after
    # the first part's last step holds Ann's second part back until the first part's log is cut on both machines. Each
    # soldier carries a Skulljack from the launch (@equip can refuse a soldier's utility slot; the aliens' turn needs
    # none, and Skulljacks change nothing in it).
    # Part 1, hack: a guest's hack in a shared turn.
    # 1. Ann drops an ADVENT captain, and a soldier of Bob's skulljacks it (a soldier with the ability). The skulljack
    #    is kept and goes out with the token. Its visualization, X2Action_SKULLJACK (an X2Action_Hack), opens the
    #    hacking screen on Bob's machine, and the visualizer waits for that screen: Bob starts the hack, the screen
    #    submits FinalizeSKULLJACK, and only then does Bob return the token. Ann's machine runs X2Action_SKULLJACK in
    #    its replay, where the hacking screen starts the hack and closes by itself: Ann takes the turn back, and no
    #    hacking screen stays open on her machine. Both copies hold the same units after the hack.
    # 2. Then Ann drops a trooper, and each copy logs the hit chance a Skulljack of Bob's soldiers has on it (@hitchance,
    #    as the HUD reads it): the trooper is no officer, so the game does not force the hit, and the co-op calc gives the
    #    single-player chance, not the multiplayer 0 (CoopToHitCalc_StasisLance). Bob takes the token and dominates it
    #    with a soldier (the ability is granted at the step): the trooper becomes an XCom unit, and the AbilityActivated
    #    listener gives it to Bob's slot on his machine (CoopOwnership.InheritOwners). Both copies hold the same units
    #    after the domination, and Ann's has the trooper as Bob's. Each copy shows the trooper's flag with Bob's name tag
    #    (BOB) in its last @shot: the flag check of the unit flag listener, which has no other test of a flag that
    #    changes sides.
    # Part 2, aliens' turn (from test_shared_alien_turn): the host streams the aliens' frames while the turn runs, so
    # the first shown wait of an XCOM turn covers only what Bob's replay has left of the aliens' turn when the turn
    # begins. Slowed to a twentieth, his replay trails the host's turn by far (before the stream, the whole replay came
    # after the turn: 40 s on the host and 37 s on Bob in the run 20261201-223002-test_shared_turn-9yx782is).
    # 3. Ann drops three troopers whose groups reveal themselves where a soldier of each player can shoot them; both
    #    players press End Turn, and the troopers act in the aliens' turn. Bob's game runs at a twentieth of its speed
    #    from after the drops until he has shown that turn, so his replay outlasts ShownWaitSeconds, which is 10 here
    #    (30 in play; the length of the aliens' turn varies, and Bob's replay took 21.5 s in one run): at a quarter,
    #    an aliens' turn of 3 s on the host took Bob 19 s (run 20261202-024203-test_shared_alien_turn-sx731i6z). His
    #    replay reports its progress, and the host waits until he has shown the turn; the host's cap is 1200 s here
    #    (@sharedlimits). His longest replay is over 10 s, and the host gave up no show wait. The run keeps the game's
    #    normal speed (Scenario.normal_speed): Zip Mode shortens the animations the slowdown stretches, and Bob's replay
    #    then trailed the host's turn by 22.1 s and 5.2 s (runs 20261209-214240-test_shared_hack-1eycqhv9,
    #    20261210-021330-test_shared_hack-gdhyfd27), against 17.4 to 161.3 s in the 12 runs before Zip Mode.
    # 4. Bob then takes the token and moves, and both copies hold the same units after his move.
    equip = [f"1|@equip {n} SKULLJACK" for n in range(6)]
    chance = "1|@hitchance with:SKULLJACKAbility:owner:1 SKULLJACKAbility newest:AdvTrooperM1"
    drops = ["1|@dropunit AdvTrooperM1 alien 10 scamper seen", "1|@waitshared"] * 3
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6[:2] + equip + SQUAD6[2:] + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@actionwatch 900",
           "1|@dropunit AdvCaptainM1 alien 3", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@screens", "1|@ustate FinalizeSKULLJACK 1",
           "1|@dropunit AdvTrooperM1 alien 4", "1|@waitshared", chance, "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@ustate * any", "1|@unitsnow", "2|@shot", "1|@histinfo", NEXT_PART,
           "1|@waitsignal 120", "1|@sharedlimits shown 10", "1|@sharedlimits cap 1200",
           "1|@waitshared"] + drops
        + ["1|@sendfp", "1|@sharedready", "1|@waitturn 2", "1|@waitshared 1500", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@ustate StandardMove 1", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitfp 600", "1|@waitshared",
           "1|@useability with:SKULLJACKAbility:owner:1 SKULLJACKAbility newest:AdvCaptainM1", "1|@waitscreen UIHackingScreen 120",
           "2|@hackscreen", "3|@hackscreen", "1|@waitshared", "1|@screens", "1|@ustate FinalizeSKULLJACK 1",
           "1|@sendfp", "1|@waitfp 600", chance, "1|@waitshared", "1|@tokenrequest", "1|@waittoken",
           "1|@useability owner:1 Domination newest:AdvTrooperM1", "1|@waitshared", "1|@ustate * any", "1|@sendfp",
           "2|@shot", "1|@histinfo", NEXT_PART, "1|@signal",
           "1|@waitfp 600", "1|@waitshared", "1|@slomo 0.05", "1|@sharedready",
           "1|@waitturn 2", "1|@waitfp 900", "1|@waitshared 900", "1|@slomo 1", "1|@move mover:owner:1 2",
           "1|@waitshared", "1|@ustate StandardMove 1", "1|@sendfp", "1|@histinfo"],
    }, timeout=3000, normal_speed=True))
    a = result.logs.get("A", "")
    hack, alien = split_parts(result.logs, 2)
    ha, hb = hack.get("A", ""), hack.get("B", "")
    started, returned = hb.find("hackscreen: starting the hack"), hb.find("token returned (acted), grant")
    screens = re.findall(r"CoopHarness: screens (.*)", ha)
    shown = longest_show(alien.get("B", ""))
    result.check({"A": [PART_LINE], "B": [PART_LINE]},
                 forbid={"A": [NO_ACTIVE, "shared turn: stopped waiting after"],
                         "B": ["visualization action timed out:", "Accessed None 'PRES'", NO_ACTIVE]},
                 also=[f"hack part: {p}" for p in line_problems(hack, {
                     "A": ["actionwatch saw action X2Action_SKULLJACK (", TURN_BEGINS,
                           "shared turn: player 1 returned the token; the host runs the turn again"],
                     "B": ["kept action re-issued: ability", "hackscreen: hack done, closing",
                           "goes to player 1 with an ability of unit"],
                 }, forbid={"A": ["visualization action timed out:"]},
                    # the last @shot of each copy draws a BOB tag on a flag (any unit of Bob's; the dominated trooper's
                    # is by the CoopFlags line in domination_problems)
                    match={"A": [r"shot: drawn CoopOwnerTag on UIUnitFlagManager: BOB",
                                 r"hitchance SKULLJACKAbility source=\d+ target=\d+ AdvTrooperM1 calc="],
                           "B": [r"useability SKULLJACKAbility source=\d+ ", r"useability Domination source=\d+ .*submitted=true",
                                 r"unit \d+ AdvTrooperM1 goes to player 1 with an ability of unit \d+",
                                 r"shot: drawn CoopOwnerTag on UIUnitFlagManager: BOB",
                                 r"hitchance SKULLJACKAbility source=\d+ target=\d+ AdvTrooperM1 calc="]})]
                 + [f"hack part: {p}" for p in
                    ([] if 0 <= started < returned else [f"B: the token went back at {returned}, the hack started at {started}"])
                    + ([] if screens and "UIHackingScreen" not in screens[-1] else [f"A: hacking screen after the hack: {screens[-1:]}"])
                    + same_units(hack, "AB", "FinalizeSKULLJACK", "1") + same_units(hack, "AB", "*", "any")
                    + domination_problems(ha, hb) + skulljack_chance_problems(hack)]
                 + [f"aliens' turn part: {p}" for p in line_problems(alien, {
                     "A": [ALL_READY],
                     "B": ["game speed 0.05", "kept action re-issued: ability", "token returned (acted), grant"],
                 }, match={"B": [r"show progress: frame \d+ of \d+ hung=false"]})]
                 + ([] if shown > 10 else [f"aliens' turn part: B: its longest replay took {shown:.1f} s, too short to outlast 10 s"])
                 + [f"aliens' turn part: {p}" for p in same_units(alien, "AB", "StandardMove", "1")]
                 + show_wait_problems(a))


AWAY_HOLD = "shared turn: the aliens' frames wait until a guest that dropped is back"


def drop_problems(a: str) -> list[str]:
    """Part 2, host A: Bob's game left in the aliens' turn (between "shared turn ends" and the next "shared turn
    begins"), aliens' frames came due while he was away (AWAY_HOLD, which starts his second process) and he connected
    again before that turn ended. Those frames stay due, and no aliens' frames went out from his join to his
    acknowledgement of the mission history; they went out after it, before the next XCOM turn began. Break:
    CoopSharedTurn.MaySync lets the frames go to a guest that has not acknowledged the mission history."""
    ends = a.find("shared turn ends")
    begins = a.find(TURN_BEGINS, ends)
    left = a.find("shared turn: player 1 left", ends)
    if not 0 <= ends < left < begins:
        return [f"A: Bob left at {left}, not in the aliens' turn ({ends} to {begins})"]
    connected = a.find("player 1 joined the running mission", left)
    if not 0 <= connected < begins:
        return [f"A: Bob joined at {connected}, after the aliens' turn ended at {begins}: the aliens' turn was too short"]
    if not 0 <= a.find(AWAY_HOLD, ends) < connected:
        return ["A: no aliens' frames were due while Bob was away, before he joined"]
    ack = a.find("cmd=CoopMissionHistoryAck", connected)
    streamed = a.find(ALIEN_STREAMED, connected)
    if not 0 <= ack < begins:
        return [f"A: Bob acknowledged the mission history at {ack}, not in the aliens' turn (it ended at {begins})"]
    if 0 <= streamed < ack:
        return [f"A: the aliens' frames went out at {streamed}, after Bob joined ({connected}) and before he "
                f"acknowledged the mission history ({ack})"]
    if not 0 <= streamed < begins:
        return [f"A: the aliens' frames due when Bob joined did not go out after his acknowledgement ({ack}) before "
                f"the XCOM turn began ({begins})"]
    return []


def test_shared_alien_stream(play):
    # Two parts in one mission, one after the other (split_parts); Bob's signal after the first part's last step holds
    # Ann's second part back until the first part's log is cut on both machines. Cutscenes play (Scenario.cutscenes):
    # the Chosen's reveal card and the pods' reveal matinees are part of what the guest shows.
    # Part 1, a live aliens' turn: the guests see the aliens as the host's game plays them, not after it.
    # 1. Ann drops the Warlock 8 tiles out with its group's scamper and shoots it: its reveal and the Chosen card play on
    #    both machines in XCOM's turn, and the card closes on Bob's machine (the bot closes it as a player does). She drops
    #    two troopers hidden 10 tiles out with scamper, each on a tile of its own that XCom does not see: pods that walk
    #    into sight in the aliens' turn (the three passing runs of Dec 7 revealed one to three of them then). Bob puts
    #    two soldiers on overwatch (the token goes to him for each). Both run @actionwatch 900 and press ready.
    # 2. The aliens' turn runs. On Ann's machine the host streams the aliens' frames (alien_stream_problems) and the
    #    guest has shown them when the XCOM turn begins; Bob's history holds the aliens' turn at least 3 s before the
    #    host's first show query of turn 2 when the turn took the host 8 s or more (alien_lead_problems, Bob's clock),
    #    and his @actionwatch saw a pod's reveal and alien actions in that time. Both copies hold the same units at turn 2.
    # Part 2, a drop in the aliens' turn: Ann's game runs at a twentieth of its speed from before the aliens' turn, so it
    # outlasts Bob's restart. Ann drops three troopers that reveal themselves (as in test_shared_hack), both press
    # ready, and Bob's game, which holds the aliens' first frames (@waitalien), is killed. Ann notes he left, and once
    # aliens' frames are due while he is away (AWAY_HOLD) Bob's second process connects and loads the mission as a
    # watcher while the aliens' turn goes on (those frames go out only after his ack of the mission history,
    # drop_problems), Ann's game goes back to full speed, turn 3 begins and Bob takes the token and moves in it. Both
    # copies hold the same units after his move.
    drops = ["1|@dropunit AdvTrooperM1 alien 10 scamper seen", "1|@waitshared"] * 3
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + ["1|@forceplot Plot_TWN_Guerilla_LgObj_Ravine"] + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@actionwatch 900",
           "1|@dropunit ChosenWarlock alien 8 scamper seen", "1|@waitshared", "1|@shoot owner:0", "1|@waitshared",
           "1|@dropunit AdvTrooperM1 alien 10 scamper hidden", "1|@waitshared",
           "1|@dropunit AdvTrooperM1 alien 10 scamper hidden", "1|@waitshared", "1|@sendfp",
           "1|@waitfp 600", "1|@waitshared", "1|@sharedready", "1|@waitturn 2", "1|@waitshared 1500", "1|@ustate * any",
           "1|@sendfp", "1|@histinfo", NEXT_PART, "1|@waitsignal 120", "1|@waitshared"] + drops
        + ["1|@slomo 0.05", "1|@signal", "1|@sharedready", "1|@waittoast Bob is back", "1|@slomo 1", "1|@waitturn 3",
           "1|@waitshared 1500", "1|@sendfp", "1|@waitfp 900", "1|@waitshared", "1|@ustate StandardMove 1", "1|@sendfp",
           "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitfp 600", "1|@waitshared", "1|@actionwatch 900",
           "1|@useability owner:1 Overwatch owner:1", "1|@waitshared", "1|@useability newest:owner:1 Overwatch newest:owner:1",
           "1|@waitshared", "1|@sendfp", "1|@sharedready", "1|@waitalien", "1|@waitturn 2", "1|@waitfp 900",
           "1|@waitshared 1500", "1|@ustate * any", "1|@histinfo", NEXT_PART, "1|@signal", "1|@waitsignal 300",
           "1|@sharedready", "1|@waitalien"],
    }, rejoin={
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitfp 900", "1|@waitturn 3",
              "1|@waitshared 900", "1|@move mover:owner:1 2", "1|@waitshared", "1|@ustate StandardMove 1", "1|@sendfp",
              "1|@histinfo"],
    }, start_after={"B": ("A", AWAY_HOLD)}, cutscenes=True, timeout=2400, normal_speed=True))
    one, two = split_parts(result.logs, 2)
    a1, b1 = one.get("A", ""), one.get("B1", "")
    a2, b = two.get("A", ""), result.logs.get("B", "")
    first = {"A": a1, "B": b1}
    result.check({"A": [PART_LINE], "B1": [PART_LINE]},
                 forbid={"A": ["shared turn: stopped waiting after", NO_ACTIVE, "visualization action timed out:"],
                         "B1": ["Accessed None 'PRES'", "visualization action timed out:", NO_ACTIVE],
                         "B": ["Accessed None 'PRES'", "visualization action timed out:", NO_ACTIVE]},
                 also=[f"aliens' turn part: {p}" for p in line_problems(first, {
                     "A": ["shared turn: streamed the aliens' frames up to", "shared turn: the aliens' turn went out in", TURN_BEGINS,
                           "closed UIChosenReveal (as a player would)"],
                     "B": ["waitalien: the aliens' turn is here at frame", "kept action re-issued: ability",
                           "closed UIChosenReveal (as a player would)"]},
                     match={"A": [r"actionwatch instance X2Action_RevealAIBegin \("],
                            "B": [r"actionwatch instance X2Action_RevealAIBegin \("]})]
                 + [f"aliens' turn part: {p}" for p in alien_stream_problems(a1) + alien_lead_problems(a1, b1)
                    + same_units(first, "AB", "*", "any") + show_wait_problems(a1)]
                 + [f"drop part: {p}" for p in drop_problems(a2)
                    + line_problems({"A": a2, "B": b}, {
                        "A": ["shared turn: player 1 left", "player 1 watches the mission", TURN_BEGINS,
                              "shared turn: token granted to player 1"],
                        "B": ["loading the host's mission as a watcher:", "token returned (acted), grant"]})
                    + same_units({"A": a2, "B": b}, "AB", "StandardMove", "1") + show_wait_problems(a2)])


def test_shared_solo_launch(play):
    # Ann hosts co-op and launches a mission with no guest connected: the mission's history records the shared turn
    # mode all the same (a guest may join it while it runs), and Ann plays it in a shared turn.
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", SHARED, "1|@squad 4",
              "1|@tagowners 0 0 0 0", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"] + LAUNCH
        + ["1|@waitmyturn", "1|@waitshared", "1|@move owner:0 3", "1|@waitshared", "1|@sharedstate", "1|@histinfo"],
    }, timeout=900))
    result.check({"A": ["turn mode of this mission: shared", TURN_BEGINS,
                        "commit allowed: player 0 took the free token: StandardMove"]},
                 forbid={"A": ["shared turn: stopped waiting after"]})


def race_problems(text: str) -> list[str]:
    """On Ann's machine a move of Bob's soldier comes after Bob's restarted game connected and before it watches the
    mission: the move raced his reconnect."""
    joined = text.find("player 1 joined the running mission")
    watching = text.find("player 1 watches the mission", joined)
    moves = [m.start() for m in re.finditer(r"CoopContent: move unit=\d+ owner=1 ", text)]
    if joined >= 0 and watching >= 0 and any(joined < move < watching for move in moves):
        return []
    return [f"A: no move of Bob's soldier between his reconnect ({joined}) and his watching ({watching}): {moves}"]


def test_shared_holder_drop(play):
    # Bob asks for the token, moves a soldier six tiles or more, and the runner kills his game while the move plays. The
    # host holds the frames Bob streamed before it noticed he left (a partial history before "left holding the token"),
    # takes the turn back at once and the token is free. Bob's soldiers hold position for him and he counts as ready:
    # Ann presses End Turn, and the XCOM turn ends. In the next turn Ann presses Take over now and moves
    # one of Bob's soldiers. Bob's game starts again only after that move, and joins the running mission. As soon as it
    # connects, Ann moves one of Bob's soldiers again while his game loads the mission: the host plays them until Bob
    # watches the mission, as the toast says. A guest that reconnects gets a launch wait, and the host plays its soldiers
    # until it watches the mission: Ann's move right after Bob connects goes through. Bob then watches the mission; his
    # soldiers are his again, and he moves one in the same XCOM turn.
    # As soon as Bob's connection closes, Ann's turn counter says that he lost contact; after Take over now one toast
    # says what became of him, and none that he left the game.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@waitline Bob dropped", "1|@waitshared",
           "1|@sharedready", "1|@waitturn 2", "1|@waitshared",
           "0.5|@clickui CoopTakeOverButton", "1|@waittoast play for them", "1|@move owner:1 3", "1|@waitshared",
           "1|@waitjoins 3", "1|@move owner:1 2", "1|@waitshared",
           "1|@waittoast Bob is back", "1|@waitshared", "1|@sendfp", "1|@waitfp 900", "1|@waitshared",
           "1|@ustate StandardMove 1", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@tokenrequest", "1|@waittoken",
           "0.5|@move newest:owner:1 6", "1|@sharedstate"],
    }, rejoin={
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitfp 900", "1|@waitshared",
              "1|@move newest:owner:1 3", "1|@waitshared", "1|@sendfp", "1|@waitfp 600", "1|@ustate StandardMove 1",
              "1|@histinfo"],
    }, start_after={"B": ("A", "CoopContent: move unit=")}, timeout=1800, normal_speed=True))
    a = result.logs.get("A", "")
    result.check({
        "A": ["shared turn: player 1 left holding the token", "player 1 left holding the token: the host runs initiative",
              "Take over now pressed", "player 1 watches the mission"],
        "B1": ["token granted (grant", "token held: acting in the shared turn at frame", "shared turn: streamed frames up to"],
        "B": ["loading the host's mission as a watcher:", "kept action re-issued: ability",
              "token returned (acted), grant"],
    }, forbid={"A": ["alien=0 lost=", "shared turn: stopped waiting after", NO_ACTIVE,
                     "is player 1's soldier, this is player 0", "toast shown: Bob left the game"],
               "B1": ["Accessed None 'PRES'", NO_ACTIVE], "B": ["Accessed None 'PRES'", NO_ACTIVE]},
       match={"A": [r"commit allowed: player 0 took the free token: StandardMove of unit \d+",
                    r"move unit=\d+ owner=1 .* submitted=true"]},
       also=race_problems(a) + same_units(result.logs, "AB", "StandardMove", "1") + show_wait_problems(a)
       + drop_stream_problems(a) + lost_contact_problems(a, "Bob") + away_ready_problems(a))


def test_shared_threeplayers(play):
    # Three players, one soldier each. Ann holds the token without acting; Bob, then Cat confirm a move each, so both
    # actions wait (double queue). When Ann gives the token back, Bob's action goes off, and Cat's goes off after it:
    # the frames of Bob's queued action do not drop it (CoopSharedTurn.PendingMark). The host relays Bob's frames to
    # Cat before it takes the turn back, Cat's turn counter names who she waits for, and all three copies hold the same
    # units after both moves. Then Ann drops a captain and holds the token again; Bob confirms a skulljack, then Cat
    # a shot at the same captain. Bob's hack kills the captain: two chains of frames, the hack and its finalize. Cat's
    # shot waits on a target that has changed, so it is dropped and she would confirm again (CoopSharedTurn.KeptChange).
    # The host relays the history to Cat once, after Bob returned the token and not while he holds it, and the three
    # copies hold the same units after the finalize. Setup the game's steps can fix: the captain stands where Bob's
    # soldier, after its move, sees it from a tile it can still reach ("seen reach:owner:1"), so his one-action
    # skulljack has a target; "seen" also puts it in Cat's sight. Bob's move is 4 tiles and Cat's 2, so Cat's short path
    # is unlikely to meet the tile Bob ends on. No step waits on another player's confirm (a guest's status line shows
    # only its own place in the queue), so Cat confirms her shot 8 s after the token goes to Ann: Bob confirms within
    # about 1 s, and Ann gives the token back by herself after 15 s.
    equip = [f"1|@equip {n} SKULLJACK" for n in range(3)]
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", "0.01|@players 3",
              "1|@waitguests 2", "1|@waitloaded 2", "1|@hud", SHARED] + MISSION[:2] + equip + MISSION[2:]
        + ["1|@waitshared", "1|@sendfp", "1|@tokenrequest", "1|@waittoken", "1|@waitfp 600", "1|@waitshared",
           "1|@ustate StandardMove 1", "1|@ustate StandardMove 2",
           "1|@dropunit AdvCaptainM1 alien 3 seen reach:owner:1", "1|@waitshared", "1|@sendfp", "1|@tokenrequest",
           "1|@waittoken",
           "1|@waitfp 600", "1|@waitshared", "1|@ustate FinalizeSKULLJACK 1", "1|@histinfo",
           "1|@sharedready", "1|@waitturn 2", "1|@waitshared 1500", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + guest(1)
        + ["1|@waitturn 1", "1|@waitfp 600", "1|@waitcounter Ann is acting", "1|@move owner:1 4", "1|@waitshared",
           "1|@sendfp", "1|@ustate StandardMove 1", "1|@ustate StandardMove 2", "1|@waitfp 600",
           "1|@waitcounter Ann is acting",
           "1|@useability with:SKULLJACKAbility:owner:1 SKULLJACKAbility newest:AdvCaptainM1",
           "1|@waitscreen UIHackingScreen 120", "2|@hackscreen", "3|@hackscreen", "1|@waitshared",
           "1|@ustate FinalizeSKULLJACK 1", "1|@sendfp", "1|@histinfo",
           "1|@sharedready", "1|@waitturn 2", "1|@waitshared 1500", "1|@histinfo"],
        "C": ["1|@playername Cat"] + guest(2)
        + ["1|@waitturn 1", "1|@waitcounter Ann is acting", "4|@move owner:2 2", "1|@waitshared",
            # no step waits on another player's confirm (a guest's status line shows only its own place): Cat confirms
            # 8 s after the token goes to Ann, after Bob's
           "1|@ustate StandardMove 1", "1|@ustate StandardMove 2", "1|@waitcounter Ann is acting", "8|@shoot owner:2",
           "1|@waitcounter next after Bob",
           "1|@waitshared", "1|@ustate FinalizeSKULLJACK 1", "1|@histinfo",
           "1|@sharedready", "1|@waitturn 2", "1|@waitshared 1500", "1|@histinfo"],
    }, timeout=2400, normal_speed=True))
    result.check({
        "A": ["shared turn: player 1 returned the token; the host runs the turn again",
              "shared turn: kept action of player 1 went from frame", "shared turn: kept action of player 2 went from frame"],
        "B": ["kept action re-issued: ability", "token returned (acted), grant",
              "turn counter: SHARED TURN / You're next after Ann / "],
        "C": ["turn counter: SHARED TURN / Your order waits / ",
              "turn counter: SHARED TURN / You're next after Bob / ", "kept action follows queued actions",
              "kept action re-issued: ability", "kept action dropped",
              "kept action changed by queued actions", "toast shown: This ability is not available for this target.",
              "sound: NegativeSelection2Cue (kept action dropped)"],
    }, forbid={"A": ["alien=0 lost=", "shared turn: stopped waiting after", NO_ACTIVE],
               "B": ["Accessed None 'PRES'", NO_ACTIVE],
               "C": ["Accessed None 'PRES'", NO_ACTIVE, "status line: Shared turn", "toast shown: Waiting for"]},
       also=same_units(result.logs, "ABC", "StandardMove", "1") + same_units(result.logs, "ABC", "StandardMove", "2")
       + same_units(result.logs, "ABC", "FinalizeSKULLJACK", "1")
       + show_wait_problems(result.logs.get("A", "")) + relay_problems(result.logs.get("A", ""))
       + alien_stream_problems(result.logs.get("A", "")) + alien_guest_problems(result.logs.get("A", ""), 2))


# the first turn of a map waits for the guests on their way to it (CoopTacticalRuleset.TurnPhase_CoopStartHold), and the
# time each copy shows that turn's banner by the system clock, which the copies of one PC share (CoopTurnBanner.Show)
HOLD_WAITS = "start hold: the first turn waits for player 1: "
HOLD_ENDS = re.compile(r"^\[(\d+\.\d+)\] CoopShared: start hold: ends after ([\d.]+) s", re.M)
FIRST_BANNER_MS = re.compile(r"turn banner: the first turn of this map shows at (\d+) ms past midnight")
CLOSED = re.compile(r"^\[(\d+\.\d+)\] CoopRole: a connection closed: roll call", re.M)


def together_problems(logs: dict[str, str], keys: str) -> list[str]:
    """Each copy shows the first turn's banner within 100 ms of the first copy's (the host's)."""
    times = {}
    for key in keys:
        found = FIRST_BANNER_MS.search(logs.get(key, ""))
        if found is None:
            return [f"{key}: no time of the first turn's banner"]
        times[key] = int(found.group(1))
    host = times[keys[0]]
    return [f"{key}: the first turn's banner at {at} ms, {at - host} ms after the host's at {host} ms"
            for key, at in times.items() if abs(at - host) > 100]


def hold_order_problems(a: str, released: str, least: float) -> list[str]:
    """The host's first turn waited for player 1 (HOLD_WAITS) until the line `released`, and began after that: the hold
    ended after at least `least` s, and the turn began after its end."""
    waits, free, end, begins = a.find(HOLD_WAITS), a.find(released), HOLD_ENDS.search(a), a.find(TURN_BEGINS)
    if min(waits, free, begins) < 0 or end is None:
        return [f"A: hold lines missing (waits {waits}, released {free}, end {end is not None}, turn {begins})"]
    found = [] if waits < free < end.start() < begins else [
        f"A: the hold waited at {waits}, let player 1 go at {free}, ended at {end.start()}, and the turn began at {begins}"]
    return found + ([] if float(end.group(2)) >= least else [f"A: the hold ended after {end.group(2)} s, not {least} s"])


START_WITHOUT_DRAWN = "shot: drawn CoopStartWithoutButton on CoopHUDScreen: Start without Bob"


def hold_shot_problems(a: str) -> list[str]:
    """The host's shot of the WAITING box with Start without Bob (START_WITHOUT_DRAWN) came while the first turn waited."""
    waits, shot, end = a.find(HOLD_WAITS), a.find(START_WITHOUT_DRAWN), HOLD_ENDS.search(a)
    return [] if end and 0 <= waits < shot < end.start() else [
        f"A: the shot of Start without Bob at {shot}, not between the hold's start at {waits} and its end"
        f" at {end.start() if end else None}"]


def test_shared_start_slow_guest(play):
    # The user's decision Q116: the first shared turn of a mission waits for every guest's map. The runner freezes Bob's
    # game for 20 s as it starts to load the mission map (a hang with its socket open, as on a slow PC; a load is a
    # heartbeat phase, so the host keeps the guest: test_heartbeat_slow_load). The host's rules stop before the turn,
    # with its input off, until Bob watches the mission. Meanwhile Ann's WAITING box says that Bob loads, with Start
    # without Bob (@shot). Then the turn begins, Ann moves, and the turn's banner shows on both copies within 100 ms.
    # Break: the host begins the turn while Bob loads (no TurnPhase_CoopStartHold): the turn begins before "player 1
    # watches the mission", and Bob's banner comes with the answer to his watching, seconds after Ann's (run
    # 20261208-014015-test_shared_turn-86liok7d: Ann's turn at 59.63 s, Bob watching at 63.66 s).
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD + LAUNCH
        + ["1|@waitline is loading the mission (", "0.5|@shot", "1|@waitmyturn", "1|@move owner:0 2", "1|@waitshared",
           "1|@sendfp", "1|@waitfp 600", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitfp 600", "1|@waitshared", "1|@sendfp", "1|@histinfo"],
    }, freezes=[("B", "B", "loading the host's mission as a watcher:", 20)], timeout=1200))
    print(f"screenshots: {result.shots}")
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": [HOLD_WAITS + "connected, it loads the map", "start hold: input Multiplayer_Inactive until the first turn begins",
              "start hold: player 1 no longer holds the first turn after", "it watches the mission", TURN_BEGINS],
        "B": ["turn banner: SHARED TURN (player 0)"],
    }, forbid={"A": ["the host pressed Start without them", "stopped waiting for guests after", NO_ACTIVE],
               "B": ["Accessed None 'PRES'", NO_ACTIVE]},
       match={"A": [r"move unit=\d+ owner=0 .* submitted=true"]},
       also=hold_order_problems(a, "player 1 watches the mission", 15) + hold_shot_problems(a)
       + together_problems(result.logs, "AB") + banner_problems("A", a) + first_turn_banner_problems("B", b))


def test_shared_start_guest_drops(play):
    # The user's decision Q124: a guest whose game dies while it loads the mission is away. The runner kills Bob's game
    # while its mission map loads (its steps end on that map's first frame, as test_guestdies_launch[load]): the first
    # shared turn waited for Bob, the hold lets him go within 2 s of the host's sight of his closed connection (not
    # after CoopLink's wait for the build's guests), and the turn begins; Bob's soldiers wait for him. Bob starts again
    # once the turn has begun, joins the running mission and moves his own soldier. Break: the hold keeps waiting for a
    # guest whose connection closed (until the roll call ends, or the 120 s of WaitForGuestsSeconds), or looks only
    # after the mission's start has played on the visualizer (run 20261208-032453-test_shared_start_guest_drops-zb40bo0f:
    # no line of Bob's reconnect, and the hold let him go 5.46 s after the close).
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD + LAUNCH
        + ["1|@waitmyturn", "1|@move owner:0 2", "1|@waitshared", "1|@waitjoins 3", "1|@waitloaded 2", "1|@sendfp",
           "1|@waitfp 900", "1|@waitshared", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST + ["1|@waitmapchange"] * 2,
    }, rejoin={
        "B": [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitfp 900", "1|@waitshared",
              "1|@move owner:1 2", "1|@waitshared", "1|@sendfp", "1|@histinfo"],
    }, start_after={"B": ("A", "start hold: ends after")}, timeout=1500))
    a, first = result.logs.get("A", ""), result.logs.get("B1", "")
    # the kill point: after the guest began to load the mission, before its map finished loading
    loading = first.find("loading the host's mission as a watcher")
    also = ["B1: the runner killed the guest before it loaded the mission, or after its map loaded"] if (
        loading < 0 or "told the host: map loaded" in first[loading:]) else []
    closed, end = CLOSED.search(a, max(a.find(HOLD_WAITS), 0)), HOLD_ENDS.search(a)
    if closed is None:
        also.append("A: no connection closed after the first turn began to wait")
    elif end and float(end.group(1)) - float(closed.group(1)) > 2:
        also.append(f"A: the hold ended {float(end.group(1)) - float(closed.group(1)):.2f} s after Bob's connection closed")
    result.check({
        "A": [HOLD_WAITS + "connected, it loads the map", "player 1 left before it loaded the mission: its soldiers still wait",
              "player 1 is back and has loaded the mission after"],
        "B": ["entering the mission as a watcher", "turn banner: SHARED TURN (player 0)"],
    }, forbid={"A": ["the host pressed Start without them", "stopped waiting for guests after", "Take over now after",
                     NO_ACTIVE],
               "B": ["Accessed None 'PRES'", NO_ACTIVE]},
       match={"A": [r"move unit=\d+ owner=0 .* submitted=true"], "B": [r"move unit=\d+ owner=1 .* submitted=true"]},
       also=also + hold_order_problems(a, "its connection closed: it is away", 0))


# the press of Start without them ends the hold (CoopDropWait.NotOnItsWay) and hands the guest's soldiers to the host
# (CoopDropWait.TakeOver); the guest back on the mission plays them again (CoopDropWait.Tick, Back)
PRESS_FREES = "the host ended its wait (Start without them, Take over now): the host plays its soldiers"
PRESSED = "player 1: the host pressed Start without them after"
BOB_BACK = "player 1 watches the mission again: it plays its soldiers from its group's next turn"
HOST_MOVES_BOB = re.compile(r"CoopContent: move unit=\d+ owner=1 .* submitted=true")


def press_problems(a: str, b: str) -> list[str]:
    """Ann pressed Start without Bob once, while the first turn waited for Bob connected and loading; the press let him
    go, the turn began, Ann moved one of Bob's soldiers before he watched the mission, and Bob moved one after."""
    press = a.find(PRESSED)
    if press < 0:
        return ["A: no press of Start without Bob"]
    found = [] if a.count(PRESSED) == 1 else [f"A: {a.count(PRESSED)} hand-overs of Bob's soldiers, not the one press"]
    waits = a.rfind(HOLD_WAITS, 0, press)
    why = a[waits + len(HOLD_WAITS):a.find("\n", waits)].strip() if waits >= 0 else ""
    if not why.startswith("connected, it loads the map") or a.find("no longer holds the first turn", 0, press) >= 0:
        found.append(f"A: at the press the hold did not wait for Bob connected and loading (last reason {why!r})")
    freed, end, begins = a.find(PRESS_FREES, press), HOLD_ENDS.search(a, press), a.find(TURN_BEGINS, press)
    if not (press < freed < (end.start() if end else -1) < begins):
        found.append(f"A: press at {press}, hold let Bob go at {freed}, ended at {end.start() if end else None},"
                     f" turn at {begins}")
    watching = a.find("player 1 watches the mission", press)
    move = HOST_MOVES_BOB.search(a, press)
    if move is None or not 0 <= move.start() < watching:
        found.append(f"A: no move of Bob's soldier by Ann between the press and Bob's watching ({watching})")
    back = a.find(BOB_BACK, max(watching, 0))
    if watching < 0 or back < 0:
        found.append(f"A: Bob did not get his soldiers back once he watched (watching {watching}, back {back})")
    told = b.find("told the host: watching the mission")
    own = re.search(r"CoopContent: move unit=\d+ owner=1 .* submitted=true", b[max(told, 0):])
    if told < 0 or own is None:
        found.append(f"B: no move of his own soldier after he watched the mission (watching {told})")
    return found


def test_shared_start_without(play):
    # Ann presses Start without Bob while the first shared turn waits for Bob, who is connected and loads the mission
    # (the runner freezes his game for 40 s as it starts to load the map, as in test_shared_start_slow_guest; Ann waits
    # for his reconnect, @waitjoins 2). The press ends the hold, and it alone hands Bob's soldiers to Ann: she moves one
    # of them in the first turn. Once Bob watches the mission his soldiers are his again, as the toast says, and he
    # moves one of them in the same turn; both copies hold the same units after it. Break: the hold goes on after the
    # press (CoopDropWait.OnItsWay holds a guest whose wait the host ended), a second hand-over of Bob's soldiers (a
    # timer's), or the host keeps them once Bob watches.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD + LAUNCH
        + ["1|@waitjoins 2", "1|@waitline is loading the mission (", "1|@clickui CoopStartWithoutButton",
           "1|@waittoast play for them", "1|@waitmyturn", "1|@move mover:owner:1 2", "1|@waitshared",
           "1|@waittoast Bob is back", "1|@waitshared", "1|@sendfp", "1|@waitfp 900", "1|@waitshared",
           "1|@ustate StandardMove 1", "1|@sendfp", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitfp 900", "1|@waitshared", "1|@move mover:owner:1 2", "1|@waitshared",
           "1|@sendfp", "1|@waitfp 600", "1|@ustate StandardMove 1", "1|@histinfo"],
    }, freezes=[("B", "B", "loading the host's mission as a watcher:", 40)], timeout=1500))
    a, b = result.logs.get("A", ""), result.logs.get("B", "")
    result.check({
        "A": [HOLD_WAITS + "connected, it loads the map", PRESS_FREES, PRESSED, BOB_BACK, TURN_BEGINS],
        "B": ["turn banner: SHARED TURN (player 0)"],
    }, forbid={"A": ["Take over now after", "left before it loaded the mission", NO_ACTIVE,
                     "is player 1's soldier, this is player 0"],
               "B": ["Accessed None 'PRES'", NO_ACTIVE]},
       also=press_problems(a, b) + same_units(result.logs, "AB", "StandardMove", "1"))


# the final mission's two maps (test_endgame): the lead-up, and the showdown its kismet's Transfer To New Mission builds
FINAL_LAUNCH = ["1|@hud", "1|@squad 4", "1|@tagsquad", "1|@missions", "2|@launch MissionSource_Final", "1|@waittactical",
                "1|@missionstart"]


# GP_FortressShowdown's mission template (DefaultMissionDefs) is DestroyAvatarProject
SHOWDOWN_BRIEFING = "drop-ship briefing: start shows operation=Operation Leviathan place=Alien Fortress mission=DestroyAvatarProject"


def transfer_hold_problems(logs: dict[str, str]) -> list[str]:
    """On the showdown map (Ann's log from her @transfer, Bob's from his second mission load) the first turn waited for
    Bob, connected and loading, until he watched it, and its banner showed on both copies within 100 ms."""
    a, b = logs.get("A", ""), logs.get("B", "")
    at = a.find("cmd=@transfer")
    if at < 0:
        return ["A: no @transfer"]
    loads = [m.start() for m in re.finditer("loading the host's mission as a watcher:", b)]
    if len(loads) < 2:
        return [f"B: {len(loads)} mission loads, not the lead-up's and the showdown's"]
    showdown = {"A": a[at:], "B": b[loads[1]:]}
    # the guest's drop-ship briefing for the trip to the showdown: the mission the transfer builds, with the lead-up's
    # operation and place. Break: LaunchParams takes the mission site's own mission (AssaultFortressLeadup)
    begin = b.rfind("mission loading: begin Operation", loads[0], loads[1])
    trip = b[begin:loads[1]] if begin >= 0 else ""
    briefing = [] if SHOWDOWN_BRIEFING in trip else ["B: no drop-ship briefing names the showdown in the trip to it"]
    if "mission=AssaultFortressLeadup" in trip:
        briefing.append("B: the trip to the showdown showed the lead-up's briefing")
    return briefing + [f"showdown: {p}" for p in line_problems(showdown, {
        "A": ["transfer to GP_FortressShowdown frames=", "map=Plot_ALN_AvatarShowdown_01",
              "player 1 has to load the mission", HOLD_WAITS + "connected, it loads the map",
              "start hold: player 1 no longer holds the first turn after", "it watches the mission"]},
        forbid={"A": ["start hold: none:"]})
        + hold_order_problems(showdown["A"], "player 1 watches the mission", 0) + together_problems(showdown, "AB")]


def test_shared_start_transfer(play):
    # A final mission with shared turns. In the lead-up's first turn Ann fires its own Transfer To New Mission
    # (@transfer). The showdown is a new map build: the connection closes, Bob comes back and loads the map, and the
    # showdown's first turn waits for him again, connected and loading, until he watches it; then it begins, and its
    # banner shows on both copies within 100 ms. Break: the showdown's first unit actions skip the hold (a transfer
    # taken for a loaded game, bLoadingSavedGame, or a hold only once per mission): the turn begins while Bob loads.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + FINAL_LAUNCH
        + ["1|@waitmyturn", "1|@transfer", "1|@waittactical", "1|@waitmyturn", "1|@move owner:0 2", "1|@waitshared",
           "1|@sendfp", "1|@waitfp 600", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitmapchange", "1|@waitdrawn CoopBriefingStart 120", "2|@shot", "1|@waittactical",
           "1|@waitfp 600", "1|@waitshared", "1|@sendfp", "1|@histinfo"],
    }, timeout=1500))
    result.check({"B": ["turn banner: SHARED TURN (player 0)", "shot: shown CoopBriefingStart in the modal movie"]},
                 forbid={"A": [NO_ACTIVE], "B": ["Accessed None 'PRES'", NO_ACTIVE]},
                 match={"A": [r"move unit=\d+ owner=0 .* submitted=true"]},
                 also=transfer_hold_problems(result.logs))


# the engine's packet simulation of each copy in test_shared_link (Scenario.packet_sim): loss alone; lag on both copies,
# one way from 20 to 150 ms, with a variance that lets a packet overtake the one before it; packets held and sent out
# of order; each with light loss
LINKS = {
    "B10": {"B": PacketSim(loss=10)},
    "AB5": {"A": PacketSim(loss=5), "B": PacketSim(loss=5)},
    "lag20": {tag: PacketSim(lag=20, lag_variance=20) for tag in "AB"},
    "lag60": {tag: PacketSim(loss=1, lag=60, lag_variance=40) for tag in "AB"},
    "lag150": {tag: PacketSim(loss=1, lag=150, lag_variance=75) for tag in "AB"},
    "order": {tag: PacketSim(loss=1, order=1) for tag in "AB"},
}
# the net probe's lines of data the engine lost for good, or of a connection it marked closed without closing it. A
# tickout drop to 0 channels is the host's merge with no guest connected (CoopSession.IsConnected holds while the server
# is open): a guest that joins later gets the campaign history with it. It came 0.03 s before Bob's connection, 1.1 s
# after @hostcoop, when his join lost packets (runs 20261210-023705-test_shared_link[B10]-2yr21n8l and
# 20261210-023833-test_shared_link[AB5]-vm5v7cg1, heap\A\*.net line 2).
NET_LOSS = re.compile(r"^.* (?:data removed|tickout drop(?!: .* 0 channels)|marked closed|bunch read error): .*$", re.M)
# the round trip the engine measured on an open connection (st=2 on a guest, 3 on the host), in ms; 9999000 means no
# packet was acked in the last measuring period
NET_RTT = re.compile(r" st=[23] .* rtt=(\d+) ")


def link_problems(result, links: dict[str, PacketSim]) -> list[str]:
    """Each copy's net probe saw its packet simulation on its connection and logged no lost data. Prints the round trip
    each copy's engine measured (the probe's lines of an open connection)."""
    found = []
    for tag in "AB":
        net = result.net(tag)
        sim = links.get(tag, PacketSim())
        link = f"loss={sim.loss} lag={sim.lag} lagvariance={sim.lag_variance} order={sim.order} dup={sim.dup}"
        if f" {link}\n" not in net:
            found.append(f"{tag}: no probe line 'link: ... {link}' in heap\\{tag}\\*.net")
        found += [f"{tag}: probe: {m.group(0)}" for m in NET_LOSS.finditer(net)][:5]
        rtts = sorted(int(v) for v in NET_RTT.findall(net) if 0 < int(v) < 9999000)
        print(f"{result.name}: {tag}: round trip its engine measured: "
              + (f"{rtts[0]} to {rtts[-1]} ms, median {statistics.median(rtts):.0f} ({len(rtts)} probe lines)"
                 if rtts else "none"))
    return found


@pytest.mark.parametrize("link", LINKS)
def test_shared_link(play, link):
    # The shared turn over a link with loss, lag, jitter and reordering (LINKS). Bob moves five times in the shared
    # turn by a click while he watches: each move asks for the token, the host's grant comes after its kismet state
    # (about 20 sends in one frame), and Bob's kept order ends, his feed entry, his presence and his frames go out in
    # one frame, as in run 20261207-225505-test_shared_grenade-prpciwxd, where nothing from Bob reached the host after
    # such a frame. Each of Bob's returns reaches the host, both copies hold the same units, and the net probe saw no
    # data lost for good (link_problems). At 5% loss on each side the join can lose the host's first answer to Bob's
    # hello (test_join_lost_handshake): Bob then joins with a new attempt.
    result = play(Scenario({
        "A": [NAME_STEP["A"]] + HOST + [SHARED] + SQUAD6 + LAUNCH
        + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@waitsignal 900", "1|@waitshared",
           "1|@ustate * any", "1|@histinfo"],
        "B": [NAME_STEP["B"]] + GUEST
        + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared"]
        + ["1|@clickmove mover:owner:1 3", "1|@waitshared"] * 5
        + ["1|@ustate * any", "1|@signal", "1|@histinfo"],
    }, packet_sim=LINKS[link], timeout=1500))
    result.check({
        "A": ["shared turn: player 1 returned the token; the host runs the turn again"],
        "B": ["token returned (acted), grant"],
    }, forbid={"A": [NO_ACTIVE], "B": ["Accessed None 'PRES'", NO_ACTIVE]},
       also=same_units(result.logs, "AB", "*", "any") + link_problems(result, LINKS[link]))


GUEST_STREAM = re.compile(r"CoopShared: shared turn: streamed frames up to \d+ to the host, (\d+) pieces")
# @padframe's size in test_shared_link_stream: 100 KB are about 169 pieces of 608 bytes (200 KB went out as 337)
LINK_STREAM_PAD_KB = 100
# a partner's beat a copy heard this many seconds after the one before (CoopHeartbeat: "player N beat again after N s",
# logged from 6 s on). Paced in batches of 48 the gaps were at most 6 s at 60 ms lag, 40 ms variance and 1% loss (run
# 20261208-131614-test_shared_link_stream-afm8djlz); with BATCH_PIECES at 512 the host heard nothing from Bob for 12 s
# and 18 s while his stream went out (runs 20261208-131737-...-s8v0uckp and 20261208-141210-...-zgzvwp_b)
BEAT_AGAIN = re.compile(r"CoopHeartbeat: heartbeat: player (\d+) beat again after (\d+) s")
MAX_BEAT_GAP = 10


def beat_gap_problems(logs: dict[str, str]) -> list[str]:
    """Each copy heard its partners' beats less than MAX_BEAT_GAP seconds apart."""
    return [f"{key}: player {slot}'s beat came {gap} s after the one before (limit {MAX_BEAT_GAP - 1} s)"
            for key, text in sorted(logs.items()) for slot, gap in BEAT_AGAIN.findall(text) if int(gap) >= MAX_BEAT_GAP]


# a history transfer of the pacer: its pieces and seconds (CoopHistoryPacer)
TRANSFER_DONE = re.compile(r"CoopHandoff: history transfer done: (\d+) pieces in \d+ batches, ([\d.]+) s")
# the pieces a second of the median transfer of 300 pieces or more, over both copies, at 60 ms lag, 40 ms variance and
# 1% loss. The engine's own NAKs carried 27 to 39 (median 35, run 20261208-141204-test_shared_link_stream-m3pacv3c);
# at a fixed 60 ms lag, with no out-of-order acks, 129 to 261 (median 150, run 20261208-140705-...-aj94pz9v)
MIN_STREAM_RATE = 70


def transfer_rate_problems(logs: dict[str, str]) -> list[str]:
    """The median history transfer of 300 pieces or more carried MIN_STREAM_RATE pieces a second or more. Prints each
    rate."""
    rates = sorted(int(n) / float(s) for text in logs.values() for n, s in TRANSFER_DONE.findall(text)
                   if int(n) >= 300 and float(s) > 0)
    print("history transfers of 300 pieces or more, pieces a second: " + (", ".join(f"{r:.0f}" for r in rates) or "none"))
    if not rates:
        return ["no history transfer of 300 pieces or more"]
    median = statistics.median(rates)
    return [] if median >= MIN_STREAM_RATE else [
        f"the median history transfer of 300 pieces or more carried {median:.0f} pieces a second (limit {MIN_STREAM_RATE})"]


def test_shared_link_stream(play):
    # test_shared_turn over a link with 60 ms lag, 40 ms jitter and 1% loss on each side. Before his last move Bob adds a
    # frame of 100 KB (@padframe), so the move's frames go out with the token as one stream of 300 pieces or more (the
    # move's own frames were 174 to 424 pieces; with the pad 343 to 593). An action's own frames alone were 107 to 415
    # pieces in the runs of 2026-12-08, too few to fill the channel every time (at most 230 in run
    # 20261208-123852-test_shared_link_stream-34dqjvrg). Unpaced, such a stream filled the channel: the jitter reorders
    # the acks, the engine's own NAKs drained the queue behind the first 127 pieces at about 30 pieces a second, and
    # Bob's beats waited behind it, so his game left a working link after 11 s ("link lost one way"; 394 pieces in run
    # 20261208-114822-test_shared_turn-v1tebohf). Paced in batches of 48 (CoopHistoryPacer.BATCH_PIECES), his beats,
    # feed and presence pass between the batches: each copy hears the other's beats less than MAX_BEAT_GAP seconds
    # apart, and the turn ends as test_shared_turn's does. Each batch takes a round trip or more, so Bob's frames reach
    # the host just before his return: B's log measures their lead (lagged). Break: BATCH_PIECES back at 512: the host
    # heard nothing from Bob for 12 s and 18 s while his stream went out (runs
    # 20261208-131737-test_shared_link_stream-s8v0uckp, 20261208-141210-test_shared_link_stream-zgzvwp_b). Bob does not
    # leave: his deaf count waits while his paced transfer runs (CoopHeartbeat.CheckDeaf). The native DLL's link part
    # holds each NAK 100 ms, so the late ack of an older packet counts: the history transfers of 300 pieces or more
    # carry MIN_STREAM_RATE pieces a second or more (transfer_rate_problems). Break: WOTCCoopNative.ini DelayedNak=0
    # (a median of 35 a second). The aliens' turn's first show wait is printed, not checked.
    link = LINKS["lag60"]

    def paced_problems(result) -> list[str]:
        b = result.logs.get("B", "")
        sizes = [int(n) for n in GUEST_STREAM.findall(b)]
        problems = link_problems(result, link) + beat_gap_problems(result.logs) + transfer_rate_problems(result.logs)
        if not sizes or max(sizes) < 300:
            problems.append(f"B: no stream of 300 pieces or more to the host (streams: {sizes})")
        elif "pieces, in batches of 48" not in b:
            problems.append(f"B: the stream of {max(sizes)} pieces was not paced in batches of 48")
        return problems

    run_shared_turn(play, after=paced_problems, lagged=True, pad_kb=LINK_STREAM_PAD_KB, packet_sim=link,
                    first_show_limit=None)
