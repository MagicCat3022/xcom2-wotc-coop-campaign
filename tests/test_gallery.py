"""The UI gallery: two copies on the game's shipped graphics settings (as tests/test_guide.py) walk through the states
of the co-op screens, and each state is one image with the boxes its controls and the game's parts stand in
(CoopContentTests.LogBoxes). Three runs hold the 24 states; a slice runs the runs that hold its own states and looks
at every image:

    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery[avenger]"
    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery[turns]"
    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery[shared]"

A run writes <workspace>\\gallery\\<branch>-<sha>\\<state>-<copy>.png and adds the state's boxes and problems to
boxes.json in that folder (GALLERY_NAME names another folder). tools/gallery_sheet.py draws the contact sheet from the
folder. The two mission runs start from the fixtures that test_gallery_fixtures plays once:

    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery_fixtures"

Check 7 of tests/ui_layout.py, that the state was reached and nothing broke, fails a run. Checks 1-6, 8 and 9, the layout, fail
a state only once it is in STRICT: a slice adds the states it redesigns to STRICT when it merges, and until then they
are recorded in boxes.json and reported by gallery_sheet.py.
"""
import json
import os
import re
import subprocess
from pathlib import Path

import pytest

from coopkit import fixtures
from coopkit.build import REPO
from coopkit.lab import workspace
from coopkit.runner import RunResult, Scenario
from tests import ui_layout
from tests.test_debrief import AFTER_ACTION_STOP
from tests.test_guide import HISTORY_KB, PLAYER_VIEW, png
from tests.test_mission import GUEST_WINDOW_SHOWN, LAUNCH, NAME_STEP, OPEN_MISSION
from tests.test_strategy import GUEST, HOST
from tests.test_tactical import SQUAD6

pytestmark = pytest.mark.gallery

ALL = (1, 2, 3, 4, 5, 6, 8, 9)
# state -> the checks (1-6, 8 and 9 of ui_layout) that fail it. A slice adds the states it redesigns, as
# STRICT["tag-2p"] = ALL
STRICT: dict[str, tuple[int, ...]] = {
    "join-recent": ALL,
    "mods-differ": ALL,
    "loading-join": ALL,
    "loading-launch": ALL,
}
# the chat window's states on the Avenger: lines and input row on the framed backing; none over the Armory, where a line
# that arrives shows as a notice instead (a long line is cut inside the notice).
for state in ("chat-input", "chat-input-typed", "chat-avenger", "armory-owner", "chat-notice", "chat-notice-long"):
    STRICT[state] = ALL
# the Armory and squad slice: the thin follow bar on the top edge and the squad view's framed list
for state in ("follow-bar", "squad-view", "squad-select"):
    STRICT[state] = ALL
for state in ("host-dialog", "tag-2p", "tag-2p-open", "tag-commlink", "tag-commlink-open", "tag-commlink-after", "tag-4p", "tag-4p-open", "notice", "notice-long", "cutscene-wait"):
    STRICT[state] = ALL
# the mission HUD's states: the turn counter holds the turn and the shared turn's state, and the wait box docks under it
for state in ("wait-load", "turn-yours", "banner", "banner-gone", "shared-running", "shared-start", "shared-enemy", "drop-wait"):
    STRICT[state] = ALL
# the presence slice's states: the owner tags and the presence name carry a backing, the notices stand bottom right
for state in ("turn-other", "chat-mission", "shared-queued", "presence-look", "presence-move", "presence-aim", "presence-notice",
              "presence-shared"):
    STRICT[state] = ALL
# the debrief box (wait line and Close under the rewards) and the host's wait box
for state in ("debrief", "host-wait"):
    STRICT[state] = ALL

# the lines of the mission fixtures' saves, and the fixtures themselves
TURNS = "gallery-turns"
SHARED_FIXTURE = "gallery-shared"
FIXTURE_START = {"B": ("A", "host: co-op campaign loaded on a mission: hosting again")}
SOAK = "soak4"
SOAK_START = {"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")}


def screen(name: str) -> str:
    return rf"shot: drawn \w+ on {name}:"


# Each state: (name, run, markers). Check 7: each marker matches a line of the copy's log. A marker that starts with
# "gallery:" is looked for among the lines logged since the shot before (the step's own line); any other marker among
# the lines of the shot itself (CoopContentTests.LogDrawn).
LONG_CHAT = "I will finish the research first, then the Armory and the Command room"   # 70 characters
CHAT_BACKING = r"shot: box coop CoopChatBacking box "
CHAT_TEXT = r"shot: box coop CoopChatText text "
COUNTER = r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: "
COMMLINK = r"shot: shown UINarrativeCommLink in the 2D movie"
CENTRAL_LINE = "X2NarrativeMoments.Strategy.Central_Support_No_Supply_Income"   # a voice line of Central's, with his portrait
STATES = [
    ("join-recent", "avenger", [screen("CoopJoinScreen")]),
    ("mods-differ", "avenger", ["gallery: mods screen", screen("CoopModsScreen")]),
    ("host-dialog", "avenger", ["gallery: addresses", screen("CoopHostScreen")]),
    ("loading-join", "avenger", [screen("CoopLoadingScreen")]),
    ("tag-2p", "avenger", ["gallery: coop bar closed", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    ("tag-2p-open", "avenger", ["gallery: coop bar open", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)",
                                r"shot: drawn CoopPlayerRow on CoopHUDScreen: "]),
    ("tag-commlink", "avenger", ["gallery: coop bar closed", COMMLINK, r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    # the panel is opened while the line plays: it stays out, so the portrait covers none of it (the tag ends above the portrait);
    # when the line has ended it slides in
    ("tag-commlink-open", "avenger", ["gallery: coop bar open", COMMLINK, r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    ("tag-commlink-after", "avenger", [r"shot: drawn CoopPlayerRow on CoopHUDScreen: "]),
    ("tag-4p", "avenger", ["gallery: players 4", "gallery: coop bar closed", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(4\)"]),
    ("tag-4p-open", "avenger", ["gallery: coop bar open", r"shot: drawn CoopPlayerRow on CoopHUDScreen: P4 "]),
    ("notice", "avenger", [r"shot: drawn EventNotice on UIEventNotices: .*[Kk]ept control"]),
    ("notice-long", "avenger", ["gallery: toast", r"shot: drawn EventNotice on UIEventNotices: .*differ"]),
    ("cutscene-wait", "avenger", ["gallery: coop bar open", r"shot: drawn CoopPlayerRow on CoopHUDScreen: .*Watching a cutscene"]),
    ("chat-input", "avenger", ["gallery: chat input opened", "gallery: chat line of slot 3", CHAT_BACKING]),
    ("chat-input-typed", "avenger", ["gallery: chat text typed ok", CHAT_BACKING]),
    ("chat-avenger", "avenger", [CHAT_BACKING, CHAT_TEXT]),
    ("armory-owner", "avenger", [r"shot: screens .*UIArmory_MainMenu", "gallery: input RIGHT",
                                 "shot: drawn CoopOwnerRow on UIArmory_MainMenu: OWNER < BOB >"]),
    ("squad-select", "avenger", [r"shot: drawn (CoopSlotOwner\d on UISquadSelect|CoopSquadRow\d on CoopHUDScreen): "]),
    ("chat-notice", "avenger", [r"shot: screens .*UIArmory_MainMenu", "gallery: chat line of slot 2", r"shot: drawn EventNotice on UIEventNotices: "]),
    ("chat-notice-long", "avenger", [r"shot: screens .*UIArmory_MainMenu", "gallery: chat line of slot 2", r"shot: drawn EventNotice on UIEventNotices: "]),
    ("follow-bar", "avenger", [r"shot: screens .*UIArmory_MainMenu", r"shot: drawn CoopFollowBarText on CoopHUDScreen: Watching ",
                                "shot: drawn CoopFollowBarFit on CoopHUDScreen: fits"]),
    ("squad-view", "avenger", [screen("CoopHUDScreen"), r"shot: drawn CoopSquadRow\d on CoopHUDScreen: .+ \[Loadout\]"]),
    ("loading-launch", "avenger", [screen("CoopLoadingScreen")]),
    ("wait-load", "turns", [COUNTER + r"YOUR TURN /\s+/ -", r"shot: drawn CoopWaitText on CoopHUDScreen: \w+ is loading, their soldiers are yours in",
                            r"shot: drawn CoopStartWithoutButton on CoopHUDScreen: Start without \w+"]),
    ("turn-yours", "turns", [COUNTER + r"YOUR TURN / \w+ watches / -"]),
    ("turn-other", "turns", [COUNTER + r"\w+'S TURN / You watch / -"]),
    ("chat-mission", "turns", [GUEST_WINDOW_SHOWN, CHAT_BACKING, CHAT_TEXT]),
    ("presence-look", "turns", [r"shot: drawn CoopPresenceRing on the map: Ann (?:cursor|unit)", r"shot: box coop CoopPresenceName text "]),
    ("presence-move", "turns", [r"shot: drawn CoopPresencePath on the map: Ann \d+ points"]),
    ("presence-aim", "turns", [r"shot: drawn CoopPresenceRing on the map: Ann target", r"shot: box coop CoopPresenceName text "]),
    ("presence-notice", "turns", [r"shot: drawn EventNotice on UIEventNotices: Reload Ann\W+\w+", r"shot: drawn EventNotice on UIEventNotices: .*Overwatch"]),
    ("banner", "turns", [r"shot: drawn CoopTurnBannerText on UITurnOverlay: "]),
    ("banner-gone", "turns", [COUNTER + r"YOUR TURN / "]),
    ("debrief", "turns", [screen("CoopDebriefScreen")]),
    ("host-wait", "turns", [r"shot: screens "]),
    ("shared-running", "shared", [COUNTER + r"SHARED TURN / to finish / \d"]),
    ("shared-queued", "shared", [COUNTER + r"SHARED TURN / \w+ acts, you're next / \d"]),
    ("presence-shared", "shared", [r"shot: drawn CoopPresenceRing on the map: Bob unit", r"shot: box coop CoopPresenceName text "]),
    ("shared-enemy", "shared", [r"shot: screens "]),
    ("shared-start", "shared", [COUNTER + r"SHARED TURN / "]),
    ("drop-wait", "shared", [r"shot: drawn CoopWaitText on CoopHUDScreen: \w+ dropped, their soldiers are yours in"]),
]
ORDER = {name: i for i, (name, _, _) in enumerate(STATES)}
MARKERS = {name: markers for name, _, markers in STATES}
RUN_OF = {name: run for name, run, _ in STATES}
# Check 7's other half: lines a state's shot must not log. The ring on Ann's selected soldier has no name label: the
# soldier's flag carries her tag (E12).
FORBIDDEN = {"turn-other": [r"shot: box coop CoopPresenceName text "]}

MOD_WARNING = re.compile(r"Accessed None[^\n]*\n[^\n]*\n\s*Function WOTCCoopCampaign\.\w+:\w+:\d+")
RED_SCREEN = re.compile(r"shot: screens .*UIRedScreen\(shown\)")


def gallery_folder() -> Path:
    """<workspace>\\gallery\\<branch>-<sha>, or GALLERY_NAME in place of that name."""
    name = os.environ.get("GALLERY_NAME")
    if not name:
        git = lambda *args: subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, check=True).stdout.strip()
        name = f"{git('rev-parse', '--abbrev-ref', 'HEAD').replace('/', '-')}-{git('rev-parse', '--short=7', 'HEAD')}"
    return workspace() / "gallery" / name


class Gallery:
    """The @shot steps of one run, in the order each copy takes them, and what each state's image and log say."""

    def __init__(self, run: str):
        self.run = run
        self.taken: dict[str, list[str]] = {}

    def shot(self, tag: str, state: str, delay: float = 1) -> str:
        assert RUN_OF[state] == self.run, f"{state} belongs to the {RUN_OF[state]} run"
        self.taken.setdefault(tag, []).append(state)
        return f"{delay}|@shot"

    def collect(self, result: RunResult) -> list[str]:
        """Writes each state's image to the run's folder and the gallery folder, adds its boxes and layout problems to
        the gallery folder's boxes.json, and returns the problems that fail the run: check 7 of every state, a mod's
        "Accessed None" or a red screen in any log, and the checks 1-6, 8 and 9 of the states in STRICT."""
        folder = result.outdir / "gallery"
        folder.mkdir(exist_ok=True)
        keep = gallery_folder()
        keep.mkdir(parents=True, exist_ok=True)
        index = keep / "boxes.json"
        entries = json.loads(index.read_text(encoding="utf-8")) if index.exists() else {}
        found = []
        for tag, states in self.taken.items():
            files = [name for name in result.shots if name.startswith(f"{tag}-")]
            parts = result.logs.get(tag, "").split("CoopContent: shot taken")
            blocks = parts[1:]
            if len(files) != len(states) or len(blocks) != len(states):
                found.append(f"{tag}: {len(files)} images and {len(blocks)} logged shots for {len(states)} @shot steps")
                continue
            for n, (state, name) in enumerate(zip(states, files)):
                image = f"{state}-{tag}.png"
                data = png((result.outdir / name).read_bytes())
                (folder / image).write_bytes(data)
                (keep / image).write_bytes(data)
                before = parts[n]
                missing = [m for m in MARKERS[state] if not re.search(m, before if m.startswith("gallery:") else blocks[n])]
                shots = ui_layout.parse(blocks[n])
                layout = ui_layout.check(shots[0]) if shots else []
                if not shots:
                    missing.append("no box lines")
                found += [f"{tag} {state}: reached marker {m!r} is not in the log" for m in missing]
                found += [f"{tag} {state}: the log has {m!r}" for m in FORBIDDEN.get(state, ()) if re.search(m, blocks[n])]
                strict = [p for p in layout if p.check in STRICT.get(state, ())]
                found += [f"{tag} {state}: {p}" for p in strict]
                found += [f"{tag} {state}: {box} is still shown" for box in
                          (ui_layout.transient(shots[0]) if shots and state == "banner-gone" else [])
                          if 3 in STRICT.get(state, ())]
                entries[f"{state}-{tag}"] = {
                    "state": state, "copy": tag, "run": self.run, "order": ORDER[state], "image": image,
                    "layer": shots[0].layer if shots else "", "reached": not missing,
                    "boxes": [vars(box) for box in shots[0].boxes] if shots else [],
                    "problems": [str(p) for p in layout],
                }
        for tag, text in result.logs.items():
            text = text.split("cmd=@quit")[0]  # the teardown of a copy that quits is not the screens' fault
            found += [f"{tag}: mod warning: {m.group(0).splitlines()[-1].strip()}" for m in MOD_WARNING.finditer(text)][:3]
            found += [f"{tag}: red screen" for _ in RED_SCREEN.finditer(text)][:1]
        index.write_text(json.dumps(entries, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        return found


def avenger(g: Gallery) -> Scenario:
    """Ann loads the 4-mission campaign (it hosts again by itself) and grows it, so that Bob's join shows its progress;
    Bob joins from the main menu. Bob's menu screens first, then both on the Avenger: control refused, the player panel
    with two players closed and open, with four (Cleo and Dan are pretend), Bob in a story movie, chat, the Armory,
    Bob following into it, Squad Select (the squad panel) and the launch."""
    shot = g.shot
    host = ([NAME_STEP["A"], "1|@port {port}", "2|@loadfile {fixture}", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}",
             "2|@hud", "1|@galleryaddresses", "2|@coopbar open", "1|@clickrow CoopPlayersList 1", shot("A", "host-dialog", 3), "1|@closescreen CoopHostScreen",
             "1|@waitconn", "1|@waitloaded 1", "1|@waitprompt", "1|@batonanswer no",
             "2|@coopbar closed", shot("A", "tag-2p", 2), "1|@coopbar open", shot("A", "tag-2p-open", 2),
             "1|@coopbar closed", f"1|@narrative {CENTRAL_LINE}", shot("A", "tag-commlink", 1.5), "0.3|@coopbar open",
             shot("A", "tag-commlink-open", 2), "12|@hud", shot("A", "tag-commlink-after", 2),
             "6|@galleryplayers 4", "3|@coopbar closed", shot("A", "tag-4p", 2), "1|@coopbar open",
             shot("A", "tag-4p-open", 2),
             "1|@waitactivity 1 watching a cutscene", "1|@coopbar open", shot("A", "cutscene-wait", 2),
             "1|@gallerychat 2 The Armory is free", "1|@gallerychat 3 On my way", "1|@chatopen",
             shot("A", "chat-input", 1),
             "1|@chattype Squad is ready, launching", shot("A", "chat-input-typed", 1), "1|@chatsend Squad is ready", shot("A", "chat-avenger", 1),
             "3|@armory 0", "1|@listselect last", "1|@input RIGHT", shot("A", "armory-owner", 3),
             "1|@gallerychat 2 Heading to the Armory too", shot("A", "chat-notice", 2),
             f"1|@gallerychat 2 {LONG_CHAT}", shot("A", "chat-notice-long", 12),
             "20|@hud", "1|@galleryplayers 2"] + SQUAD6 + ["1|@geoscape", "10|@screens"] + OPEN_MISSION
            + [shot("A", "squad-select", 2), "1|@sendfp", "8|@tagsquad", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0", "1|@waittactical",
            "1|@missionstart", "1|@histinfo"])
    guest = [NAME_STEP["B"], "1|@remember 127.0.0.1 {port} 1 Ann", "1|@remember 192.168.1.20 7778 1 Dan",
             "30|@menurebuild", "1|@gallerymods", shot("B", "mods-differ", 2), "1|@closescreen CoopModsScreen",
             "1|@clickui CoopJoinButton", shot("B", "join-recent", 2), "1|@closescreen CoopJoinScreen",
             "1|@connect 127.0.0.1 {port}", "1|@waitline Receiving the host's campaign", shot("B", "loading-join", 1),
             "1|@waitstrategy", "4|@ask", "1|@waittoast kept control", shot("B", "notice", 0.3),
             "1|@gallerytoast Cleo's mods differ: join refused (co-op mod version 1a2b3c4d, yours 5e6f7a8b)", shot("B", "notice-long", 2),
             "2|@coopbar closed", shot("B", "tag-2p", 2), "1|@coopbar open", shot("B", "tag-2p-open", 2),
             "28|@gallerycutscene 24", "2|@chatopen", "1|@chatsend Ready when you are",
             "20|@follow on", "1|@waitscreen UIArmory_MainMenu 200", shot("B", "follow-bar", 2),
             "20|@follow off", "1|@waitfp 600", shot("B", "squad-view", 2), shot("B", "squad-select", 1),
             "1|@waitmapchange", shot("B", "loading-launch", 8)]
    return Scenario({"A": host, "B": guest}, fixtures={"A": SOAK}, start_after=SOAK_START, apart=("B",), timeout=1500,
                    **PLAYER_VIEW)


def turns(g: Gallery) -> Scenario:
    """Ann loads the mission save (it hosts again by itself, in Ann's turn) and Bob joins the running mission: the
    launch wait, Ann's turn, Bob's chat, Ann's soldier selected and moved, Ann's end of turn (Bob's banner, then
    without it), Ann's win and the debrief. The mission resumes in Ann's turn: its counter shows from the start, for Ann
    and for Bob who joins it. In Ann's turn Bob sees her cursor on a soldier, her planned move, her aim at an ADVENT
    trooper and the notices of her Reload and Overwatch."""
    shot = g.shot
    host = ([NAME_STEP["A"], "1|@port {port}", "2|@loadfile {fixture}", "1|@waittactical", "1|@waitmyturn", "1|@waitconn",
             shot("A", "wait-load", 3), "1|@waitloaded 1", shot("A", "turn-yours", 4),
             # Ann's turn as Bob sees it: the cursor on the ADVENT trooper she looks at (no path shows over it: look), on a
             # tile she can walk to (move), the trooper in the shot HUD (aim), two abilities (notices), then her move and
             # her end of turn
             "1|@dropunit AdvTrooperM1 alien 6 seen", "2|@hoverunit owner:0 newest:AdvTrooperM1 60",
             "16|@hovermove owner:0 6 60", "16|@hoverstop", "1|@lookshot shooter:owner:0",
             "16|@cancelaim", "1|@useability shooter:owner:0 Reload shooter:owner:0",
             "3|@useability newest:owner:0 Overwatch newest:owner:0",
             "16|@move owner:0 4", "15|@endturn", "1|@waitmyturn"] + AFTER_ACTION_STOP
            + ["1|@waitloaded 2", shot("A", "host-wait", 3), "5|@waitpostmission", "2|@dismiss", "1|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"], "1|@remember 127.0.0.1 {port} 1", "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitwatching",
             shot("B", "turn-other", 2), "1|@waitpresence look", "0.5|@lookmarks", shot("B", "presence-look", 2),
             "1|@waitpresence move", "0.5|@lookmarks", shot("B", "presence-move", 2),
             "1|@waitpresence aim", "0.5|@lookmarks", shot("B", "presence-aim", 2),
             "1|@waitnotice Overwatch", shot("B", "presence-notice", 1),
             "1|@presskey H", "1|@chatsend Moving up on the left", shot("B", "chat-mission", 1),
             "1|@waitbanner YOUR TURN", shot("B", "banner", 0.5), shot("B", "banner-gone", 4), "2|@endturn",
             "1|@passturns", "1|@waitstrategy", "1|@waitscreen CoopDebriefScreen 300", shot("B", "debrief", 3), "1|@histinfo"]
    return Scenario({"A": host, "B": guest}, fixtures={"A": TURNS}, start_after=FIXTURE_START,
                    apart=("B",), timeout=1500, **PLAYER_VIEW)


def shared(g: Gallery) -> Scenario:
    """Ann loads the shared-turn mission save and Bob joins during the turn. Bob asks for the token and holds it with his
    cursor on a tile and a move under way (Ann sees his marks next to her own soldier), Ann asks for it and queues; both
    end the turn and the next shared turn begins; Bob's game ends."""
    shot = g.shot
    host = ([NAME_STEP["A"], "1|@port {port}", "2|@loadfile {fixture}", "1|@waittactical", "1|@waitmyturn", "1|@waitconn",
             "1|@waitloaded 1", "1|@waitshared", shot("A", "shared-running", 2),
             "6|@tokenrequest", shot("A", "shared-queued", 1), "1|@waitpresence move", shot("A", "presence-shared", 1),
             "1|@waittoken", "1|@sharedready", "1|@waitshared",
             "1|@waitturn 2", shot("A", "shared-start", 0.5), "1|@waitline dropped,", shot("A", "drop-wait", 2),
             "1|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"], "1|@remember 127.0.0.1 {port} 1", "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitshared",
             shot("B", "shared-running", 2), "1|@tokenrequest", "1|@waittoken", "1|@hovermove owner:1 5 40", "12|@holdbatch 10",
             "1|@move owner:1 4", "1|@sharedready", "1|@waitturn 2", shot("B", "shared-enemy", 0.5), "1|@waitcounter SHARED TURN", shot("B", "shared-start", 1.5), "20|@quit"]
    return Scenario({"A": host, "B": guest}, fixtures={"A": SHARED_FIXTURE}, start_after=FIXTURE_START,
                    apart=("B",), timeout=1500, **PLAYER_VIEW)


def check(result: RunResult, also: list[str], ignore: tuple[str, ...] = ()) -> None:
    """The run's own problems (RunResult.problems) and `also`, but the problems that start with a string of `ignore`: a
    copy that ends by quitting (@quit) has no "done" event and no final fingerprint."""
    found = [p for p in result.problems() if not p.startswith(ignore)]
    assert not found + also, f"{result.name}: logs in {result.outdir}\n  " + "\n  ".join(found + also)


RUNS = {"avenger": avenger, "turns": turns, "shared": shared}


@pytest.mark.parametrize("run", list(RUNS))
def test_gallery(play, run):
    # The states of one run (STATES). The mission runs need the fixtures of test_gallery_fixtures.
    gallery = Gallery(run)
    result = play(RUNS[run](gallery))
    check(result, gallery.collect(result), ("B: did not finish",) if run == "shared" else ())


@pytest.mark.parametrize("kind", ["turns", "shared"])
def test_gallery_fixtures(play, kind):
    # A co-op mission with six soldiers, three each, played to the host's turn, and saved there: the save is the
    # fixture the mission runs of test_gallery start from (the host loads it and hosts again by itself). turns: the
    # save is made in the host's second turn, as test_restart::test_midsave[hostturn] makes its own. shared: with shared
    # turns, in the first shared turn. It runs once, and again when a change breaks the saves (a new fingerprint format).
    if kind == "turns":
        host = ([NAME_STEP["A"]] + HOST + SQUAD6 + LAUNCH
                + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitmyturn", "1|@histinfo", "2|@save", "1|@quit"])
        guest = ([NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@move owner:1 4", "3|@endturn",
                                             "1|@waitmapchange", "1|@waitline The host left"])
    else:
        host = ([NAME_STEP["A"]] + HOST + ["1|@turnmode shared"] + SQUAD6 + LAUNCH
                + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@histinfo", "2|@save", "1|@quit"])
        guest = ([NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@waitmapchange",
                                             "1|@waitline The host left"])
    result = play(Scenario({"A": host, "B": guest}, apart=("B",), timeout=1500))
    name = TURNS if kind == "turns" else SHARED_FIXTURE
    check(result, [] if result.logs["A"].count("save done") else ["A: no save"],
          ("A: did not finish", "B: did not finish"))
    fixtures.store(result, "A", name, {"missions": 1, "kind": kind})
