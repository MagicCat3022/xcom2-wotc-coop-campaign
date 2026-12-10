"""The UI gallery: two copies on the game's shipped graphics settings (as tests/test_guide.py) walk through the states
of the co-op screens, and each state is one image with the boxes its controls and the game's parts stand in
(CoopContentTests.LogBoxes). The states are split into groups, each a run of its own that starts from the fastest
fixture that reaches its screens, so a slice runs the groups that hold its states and looks at every image. Both lab
pairs take a group each (pytest's default -n 2), and a whole gallery takes under 5 minutes:

    uv run pytest -m gallery -n 2 tests/test_gallery.py::test_gallery           every group
    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery[armory]" one group

    modals    join-recent, mods-differ, host-dialog, loading-join, loading-launch   (Avenger fixture, grown history)
    avenger   tag-*, notice*, cutscene-wait                                         (Avenger fixture, two copies)
    chat      chat-input, chat-input-typed, chat-avenger                            (Avenger fixture, one copy)
    armory    armory-owner, chat-notice*, follow-bar, squad-view, squad-select, guest-*  (Avenger fixture, two copies)
    presence  wait-load, turn-yours, turn-other, presence-*, chat-mission           (mission fixture, host's turn)
    debrief   banner*, summary, debrief, loot, recap, debrief-wait, host-wait        (mission fixture, host's turn)
    shared    shared-*, presence-shared, drop-wait, wait-left                      (shared-turn mission fixture)

A group writes <workspace>\\gallery\\<branch>-<sha>\\<state>-<copy>.png and adds the state's boxes and problems to
boxes.json in that folder (GALLERY_NAME names another folder); the groups of one sha merge into that one folder.
tools/gallery_sheet.py draws the contact sheet from the folder (--group and --state pick part of it). The mission
groups start from the fixtures that test_gallery_fixtures plays once:

    uv run pytest -m gallery -n 0 "tests/test_gallery.py::test_gallery_fixtures"

Check 7 of tests/ui_layout.py, that the state was reached and nothing broke, fails a run. Checks 1-6, 8 and 9, the layout, fail
a state only once it is in STRICT: a slice adds the states it redesigns to STRICT when it merges, and until then they
are recorded in boxes.json and reported by gallery_sheet.py.

Pacing: no step waits a fixed time for something another step or the game does. A copy waits for the event (@waitscreen,
@waitdrawn, @waitline, @waitnotice, @waitcounter, @waitpresence ...), and the two copies order their shots with
@signal and @waitsignal. The few fixed delays left each carry a comment that says what the delay waits for.
"""
import json
import os
import re
import subprocess
from pathlib import Path

import pytest

from coopkit import fixtures
from coopkit.build import REPO
from coopkit.lab import lock, workspace
from coopkit.runner import RunResult, Scenario
from tests import ui_layout
from tests.test_debrief import AFTER_ACTION_STOP
from tests.test_guide import HISTORY_KB, PLAYER_VIEW, png
from tests.test_mission import CHOSEN_WEAPONS, GUEST_WINDOW_SHOWN, LAUNCH, NAME_STEP, NAMES
from tests.test_strategy import GUEST, HOST, PER_PLAYER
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
for state in ("host-dialog", "tag-2p", "tag-2p-open", "tag-commlink", "tag-commlink-open", "tag-commlink-after", "tag-4p", "tag-4p-open", "notice", "notice-long", "notice-sync", "notice-away", "cutscene-wait"):
    STRICT[state] = ALL
# the co-op screen on the Avenger: the pause menu's Co-op item, the host's lobby with four players, the hosting dialog over
# it, and the guest's lobby
for state in ("pause-coop", "coop-screen-host", "coop-screen-dialog", "coop-screen-guest"):
    STRICT[state] = ALL
# the mission HUD's states: the turn counter holds the turn and the shared turn's state, and the wait box docks under it,
# or at the left edge while the selected soldier stands in its spot there (wait-left)
for state in ("wait-load", "turn-yours", "banner", "banner-gone", "shared-running", "shared-start", "shared-enemy", "drop-wait",
              "wait-left"):
    STRICT[state] = ALL
# the presence slice's states: the owner tags and the presence name carry a backing, the notices stand bottom right
for state in ("turn-other", "chat-mission", "shared-queued", "presence-look", "presence-move", "presence-aim", "presence-notice",
              "presence-shared"):
    STRICT[state] = ALL
# the owner tabs over the line-up's cards, the guest's and the host's (the host's wait box over its line-up)
for state in ("debrief", "host-wait"):
    STRICT[state] = ALL

# the lines of the mission fixtures' saves, and the fixtures themselves
TURNS = "gallery-turns"
SHARED_FIXTURE = "gallery-shared"
SOAK = "soak4"


def screen(name: str) -> str:
    return rf"shot: drawn \w+ on {name}:"


# Each state: (name, group, markers). Check 7: each marker matches a line of the copy's log. A marker that starts with
# "gallery:" is looked for among the lines logged since the shot before (the step's own line); any other marker among
# the lines of the shot itself (CoopContentTests.LogDrawn).
LONG_CHAT = "I will finish the research first, then the Armory and the Command room"   # 70 characters
# a toast whose notice is on screen when Ann opens the Armory: the game's notices switch off with it frozen on them
# (UIEventNotices times out only while active), and the first chat line there takes its place (CoopChat.RetireFrozen)
FROZEN_TOAST = "Toast frozen check"
CHAT_BACKING = r"shot: box coop CoopChatBacking box "
CHAT_TEXT = r"shot: box coop CoopChatText text "
COUNTER = r"shot: drawn CoopTurnCounter on UISpecialMissionHUD: "
COMMLINK = r"shot: shown UINarrativeCommLink in the 2D movie"
CENTRAL_LINE = "X2NarrativeMoments.Strategy.Central_Support_No_Supply_Income"   # a voice line of Central's, with his portrait
DROP_WAIT = r"shot: drawn CoopWaitText on CoopHUDScreen: \w+ dropped \d+:\d\d ago\. Their soldiers wait for them\."
# the operation the drop-ship briefing names in loading-launch (@gallerymission), in place of the host's random one: a
# name the game made (run 20261207-215945-test_gallery[modals]-p5sb64hy), so that each run's image is the same
GALLERY_OP = "Operation Forgotten Shield"
STATES = [
    ("join-recent", "modals", [screen("CoopJoinScreen")]),
    ("mods-differ", "modals", ["gallery: mods screen", screen("CoopModsScreen")]),
    ("host-dialog", "modals", ["gallery: addresses", screen("CoopHostScreen")]),
    ("loading-join", "modals", [screen("CoopLoadingScreen")]),
    ("tag-2p", "avenger", ["gallery: coop bar closed", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    ("tag-2p-open", "avenger", ["gallery: coop bar open", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)",
                                r"shot: drawn CoopPlayerRow on CoopHUDScreen: "]),
    ("tag-4p", "avenger", ["gallery: players 4", "gallery: coop bar closed", r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(4\)"]),
    ("tag-4p-open", "avenger", ["gallery: coop bar open", r"shot: drawn CoopPlayerRow on CoopHUDScreen: Dan "]),
    ("notice", "avenger", [r"shot: drawn EventNotice on UIEventNotices: .*[Kk]ept command"]),
    ("notice-long", "avenger", ["gallery: toast", r"shot: drawn EventNotice on UIEventNotices: Join refused Cleo's co-op mod differs"]),
    # the notices of the longest texts the mod posts: each shows whole, with no cut
    ("notice-sync", "avenger", [r"shot: drawn EventNotice on UIEventNotices: Out of sync Loading the host's campaign"]),
    ("notice-away", "avenger", [r"shot: drawn EventNotice on UIEventNotices: Bob is away You play for them"]),
    ("cutscene-wait", "avenger", ["gallery: coop bar open", r"shot: drawn CoopPlayerRow on CoopHUDScreen: .*Watching a cutscene"]),
    ("tag-commlink", "avenger", ["gallery: coop bar closed", COMMLINK, r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    # the panel is opened while the line plays: it stays out, so the portrait covers none of it (the tag ends above the portrait);
    # when the line has ended it slides in
    ("tag-commlink-open", "avenger", ["gallery: coop bar open", COMMLINK, r"shot: drawn CoopTag on CoopHUDScreen: Co-op \(2\)"]),
    ("tag-commlink-after", "avenger", [r"shot: drawn CoopPlayerRow on CoopHUDScreen: "]),
    ("pause-coop", "avenger", ["gallery: players 4", "shot: drawn CoopPauseItem on UIPauseMenu: Co-op"]),
    ("coop-screen-host", "avenger", [r"shot: drawn CoopLobbyPlayer3 on CoopLobbyScreen: Dan\s"]),
    # the stack hides the co-op screen under the hosting dialog
    ("coop-screen-dialog", "avenger", [screen("CoopHostScreen"), r"shot: screens .*CoopHostScreen\(shown\).*CoopLobbyScreen\(hidden\)"]),
    ("coop-screen-guest", "avenger", [r"shot: drawn CoopLobbyTitle on CoopLobbyScreen: CO-OP / You play in \S+'s campaign\."]),
    ("chat-input", "chat", ["gallery: chat input opened", "gallery: chat line of slot 3", CHAT_BACKING]),
    ("chat-input-typed", "chat", ["gallery: chat text typed ok", CHAT_BACKING]),
    ("chat-avenger", "chat", [CHAT_BACKING, CHAT_TEXT]),
    ("armory-owner", "armory", [r"shot: screens .*UIArmory_MainMenu", "gallery: input RIGHT",
                                 "shot: drawn CoopOwnerRow on UIArmory_MainMenu: OWNER < BOB >"]),
    ("squad-select", "armory", [r"shot: drawn CoopSlotOwner\d on UISquadSelect: "]),
    # the owner strip of a filled slot: a click on its arrow only previews, its middle reads GIVE and asks to give the soldier, the
    # game's own question follows; Ann answers Give and the soldier of the leftmost card is hers (Bob's screens agree)
    ("squad-owner-preview", "armory", [r"shot: drawn CoopSlotName\d on UISquadSelect: < +\w+ GIVE +>"]),
    ("squad-give", "armory", [r"shot: screens .*UIDialogueBox"]),
    ("squad-given", "armory", [r"shot: drawn CoopSlotOwner4 on UISquadSelect: < ANN >"]),
    # Bob's own Squad Select (CoopGuestSquadSelect), opened from his squad panel: the owner labels with no arrows, his
    # loadout of one of his soldiers, and the loadout change he made, shown at once while Ann's game has not taken it
    # (the batch that carries it is held)
    ("guest-squadselect", "armory", ["gallery: clickrow CoopSquadList", r"shot: drawn CoopSlotOwner\d on CoopGuestSquadSelect: [A-Z]"]),
    ("guest-loadout", "armory", [r"shot: screens .*UIArmory_Loadout\(shown\)", r"shot: drawn GuestLoadoutTrimmed on UIArmory_Loadout: "]),
    ("guest-preview-loadout", "armory", [r"shot: screens .*UIArmory_Loadout\(shown\)",
                                         r"shot: drawn GuestPreview on CoopGuestSquadSelect: soldier \d+ equip seq \d+ shown"]),
    ("guest-preview", "armory", [r"shot: drawn GuestPreview on CoopGuestSquadSelect: soldier \d+ equip seq \d+ shown"]),
    # Ann refuses Bob's next change (@refuseedit): it is undone on his screen at once, with the game's negative sound, and
    # the notice shows at once in the box at the top (the game's notices are off over his Squad Select)
    ("guest-undone", "armory", [r"shot: drawn GuestUndone on CoopGuestSquadSelect: soldier \d+ equip seq \d+ undone, the soldier holds ",
                                r"shot: drawn CoopToastText on CoopHUDScreen: Loadout change refused: "]),
    ("chat-notice", "armory", [r"shot: screens .*UIArmory_MainMenu", "gallery: chat line of slot 2", r"shot: drawn EventNotice on UIEventNotices: "]),
    ("chat-notice-long", "armory", [r"shot: screens .*UIArmory_MainMenu", "gallery: chat line of slot 2", r"shot: drawn EventNotice on UIEventNotices: "]),
    ("follow-bar", "armory", [r"shot: screens .*UIArmory_MainMenu", r"shot: drawn CoopFollowBarText on CoopHUDScreen: Watching ",
                                "shot: drawn CoopFollowBarFit on CoopHUDScreen: fits"]),
    ("squad-view", "armory", [screen("CoopHUDScreen"), r"shot: drawn CoopSquadRow\d on CoopHUDScreen: .+ \[Open Squad Select\]"]),
    ("loading-launch", "modals", ["gallery: mission name " + GALLERY_OP, r"shot: shown CoopBriefingStart in the modal movie",
                                  r"shot: drawn CoopLoadingTripLine on CoopLoadingScreen: \S"]),
    ("wait-load", "presence", [COUNTER + r"YOUR TURN /\s+/ -", r"shot: drawn CoopWaitText on CoopHUDScreen: \w+ is loading the mission \(\d+:\d\d so far\)\. Their soldiers wait for them\.",
                               r"shot: drawn CoopStartWithoutButton on CoopHUDScreen: Start without \w+"]),
    ("turn-yours", "presence", [COUNTER + r"YOUR TURN / \w+ watches / -"]),
    ("turn-other", "presence", [COUNTER + r"\w+'S TURN / You watch / -"]),
    ("chat-mission", "presence", [GUEST_WINDOW_SHOWN, CHAT_BACKING, CHAT_TEXT]),
    ("presence-look", "presence", [r"shot: drawn CoopPresenceRing on the map: Ann (?:cursor|unit)", r"shot: box coop CoopPresenceName text "]),
    ("presence-move", "presence", [r"shot: drawn CoopPresencePath on the map: Ann \d+ points"]),
    ("presence-aim", "presence", [r"shot: drawn CoopPresenceRing on the map: Ann target", r"shot: box coop CoopPresenceName text "]),
    ("presence-notice", "presence", [r"shot: drawn EventNotice on UIEventNotices: Reload Ann\W+\w+", r"shot: drawn EventNotice on UIEventNotices: .*Overwatch"]),
    ("banner", "debrief", [r"shot: drawn CoopTurnBannerText on UITurnOverlay: "]),
    ("banner-gone", "debrief", [COUNTER + r"YOUR TURN / "]),
    ("summary", "debrief", [r"shot: screens .*CoopMissionSummaryView"]),
    ("debrief", "debrief", [r"shot: drawn CoopLineupName\d on CoopAfterActionView: ANN",
                            r"shot: drawn CoopLineupName\d on CoopAfterActionView: BOB"]),
    ("loot", "debrief", [r"shot: screens .*CoopLootRecoveredView"]),
    ("recap", "debrief", [r"shot: screens .*CoopRewardsRecapView"]),
    ("debrief-wait", "debrief", [r"shot: drawn CoopWaitText on CoopHUDScreen: Waiting for Ann to finish reviewing the mission\."]),
    ("host-wait", "debrief", [r"shot: drawn CoopLineupName\d on UIAfterAction: ANN", r"shot: drawn CoopLineupName\d on UIAfterAction: BOB"]),
    ("shared-running", "shared", [COUNTER + r"SHARED TURN / Players not ready / \d"]),
    ("shared-queued", "shared", [COUNTER + r"SHARED TURN / You're next after \w+ / \d"]),
    ("presence-shared", "shared", [r"shot: drawn CoopPresenceRing on the map: Bob unit", r"shot: box coop CoopPresenceName text "]),
    ("shared-enemy", "shared", [r"shot: screens "]),
    ("shared-start", "shared", [COUNTER + r"SHARED TURN / "]),
    ("drop-wait", "shared", [DROP_WAIT]),
    # the camera puts Ann's selected soldier in the drop wait box's spot under the turn counter (@galleryunitat): the box
    # docks at the left edge under the objectives, clear of the soldier (check 3)
    ("wait-left", "shared", [r"gallery: unit at -?\d+,-?\d+ within ", DROP_WAIT]),
]
ORDER = {name: i for i, (name, _, _) in enumerate(STATES)}
MARKERS = {name: markers for name, _, markers in STATES}
GROUP_OF = {name: group for name, group, _ in STATES}
# Check 7's other half: lines a state's shot must not log. The ring on Ann's selected soldier has no name label: the
# soldier's flag carries her tag (E12). The loading screen does not call the default turn mode experimental.
FORBIDDEN = {"turn-other": [r"shot: box coop CoopPresenceName text "], "loading-launch": [r"\(experimental\)"]}
# the contact sheet's sections (tools/gallery_sheet.py): the campaign a group plays in; boxes.json's "run"
SECTION = {"modals": "avenger", "avenger": "avenger", "chat": "avenger", "armory": "avenger",
           "presence": "turns", "debrief": "turns", "shared": "shared"}

MOD_WARNING = re.compile(r"Accessed None[^\n]*\n[^\n]*\n\s*"
                         r"Function (?:WOTCCoopCampaign|WOTCCoopLabHarness)\.\w+:\w+:\d+")
RED_SCREEN = re.compile(r"shot: screens .*UIRedScreen\(shown\)")


def gallery_folder() -> Path:
    """<workspace>\\gallery\\<branch>-<sha>, or GALLERY_NAME in place of that name."""
    name = os.environ.get("GALLERY_NAME")
    if not name:
        git = lambda *args: subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, check=True).stdout.strip()
        name = f"{git('rev-parse', '--abbrev-ref', 'HEAD').replace('/', '-')}-{git('rev-parse', '--short=7', 'HEAD')}"
    return workspace() / "gallery" / name


class Gallery:
    """The @shot steps of one group's run, in the order each copy takes them, and what each state's image and log say."""

    def __init__(self, group: str):
        self.group = group
        self.taken: dict[str, list[str]] = {}

    def shot(self, tag: str, state: str, delay: float = 1) -> str:
        assert GROUP_OF[state] == self.group, f"{state} belongs to the {GROUP_OF[state]} group"
        self.taken.setdefault(tag, []).append(state)
        # the caller's delay: a shot waits for what it shows to be drawn
        return f"{delay}|@shot"

    def collect(self, result: RunResult) -> list[str]:
        """Writes each state's image to the run's folder and the gallery folder, adds its boxes and layout problems to
        the gallery folder's boxes.json (the groups run side by side, so the file is read and written under a lock),
        and returns the problems that fail the run: check 7 of every state, a mod's "Accessed None" or a red screen in
        any log, and the checks 1-6, 8 and 9 of the states in STRICT."""
        folder = result.outdir / "gallery"
        folder.mkdir(exist_ok=True)
        keep = gallery_folder()
        keep.mkdir(parents=True, exist_ok=True)
        index = keep / "boxes.json"
        made = {}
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
                made[f"{state}-{tag}"] = {
                    "state": state, "copy": tag, "run": SECTION[self.group], "group": self.group, "order": ORDER[state],
                    "image": image, "layer": shots[0].layer if shots else "", "reached": not missing,
                    "boxes": [vars(box) for box in shots[0].boxes] if shots else [],
                    "problems": [str(p) for p in layout],
                }
        for tag, text in result.logs.items():
            text = text.split("cmd=@quit")[0]  # the teardown of a copy that quits is not the screens' fault
            found += [f"{tag}: mod warning: {m.group(0).splitlines()[-1].strip()}" for m in MOD_WARNING.finditer(text)][:3]
            found += [f"{tag}: red screen" for _ in RED_SCREEN.finditer(text)][:1]
        with lock("gallery-index"):
            entries = json.loads(index.read_text(encoding="utf-8")) if index.exists() else {}
            entries.update(made)
            index.write_text(json.dumps(entries, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        return found


# ---- the steps the groups share. A step is "delay|command": the delay comes before the command. A step that follows
# an event wait or a plain command has the short delay SOON; the harness looks at a wait on the tick after its step,
# then every 0.25 s, and at the turn banner's (@waitbanner) and a watch's (@waitwatching) ten times a second
# (CoopHarness.POLL_SECONDS, FAST_POLL_SECONDS).
SOON = 0.3


def name_step(tag: str) -> str:
    return f"0.1|@playername {NAMES[tag]}"


# Ann loads a saved campaign, which hosts again by itself: from the main menu to the loaded map. @loadfile needs the
# main menu up, and UIFinalShell is on the stack from the menu's load. `first`: steps before the load (the turn mode of
# a mission save played with per-player turns: PER_PLAYER).
def load_fixture(*waits: str, first: tuple[str, ...] = ()) -> list[str]:
    return [name_step("A"), "0.1|@port {port}", *first, "0.1|@waitscreen UIFinalShell 60", f"{SOON}|@loadfile {{fixture}}",
            *waits]


# the Avenger fixture's HUD: the campaign is up and the alerts it opens with are closed
AVENGER_UP = [f"{SOON}|@waitstrategy", f"{SOON}|@waitdrawn CoopHUDScreen 60", f"{SOON}|@hud"]
# Bob joins by address from the main menu; Ann's copy may still be loading its save (the guest tries again every 3 s)
JOIN = ["0.1|@remember 127.0.0.1 {port} 1", f"{SOON}|@connect 127.0.0.1 {{port}}"]
# a mission squad and its mission, and the squad's launch as a player makes it, from the Geoscape to Squad Select
SQUAD = [f"{SOON}|@squad 6", f"{SOON}|@tagsquad", f"{SOON}|@spawnmission MissionSource_GuerillaOp Reward_Supplies"]
OPEN_SQUAD_SELECT = [f"{SOON}|@geoscape", f"{SOON}|@waittop UIStrategyMap 60", f"{SOON}|@openmission MissionSource_GuerillaOp",
                     f"{SOON}|@waitbaton", f"{SOON}|@waittop UIMission 60", f"{SOON}|@missionlaunch",
                     f"{SOON}|@waitscreen UISquadSelect 300", f"{SOON}|@waitlineup"]
# how long Ann holds the batch with Bob's loadout change: his three shots and the loadout's close fit in it
HOLD_SECONDS = 25
# a copy's turn on the mission fixtures: the map is up and the copy's group has the initiative. Ann's load of the mission
# save opens the hosting dialog once the mission's HUD is up (CoopLink.HostLoadedGame); she closes it as a player does,
# so the states show the mission's HUD (run 20261206-044938-test_gallery[presence]-98ggrvf0: every shot of Ann's was the
# dialog)
MISSION_UP = [f"{SOON}|@waittactical", f"{SOON}|@waitscreen CoopHostScreen 120", f"{SOON}|@closescreen CoopHostScreen",
              f"{SOON}|@waitmyturn"]
# Bob's copy on a mission fixture: it joins the running mission and watches Ann's turn
WATCH = [name_step("B"), *JOIN, f"{SOON}|@waittactical", f"{SOON}|@waitwatching"]
# the other copy's signal: its shots are taken
GO = f"{SOON}|@waitsignal 120"
SIGNAL = f"{SOON}|@signal"


def modals(g: Gallery) -> Scenario:
    """Ann loads the 4-mission campaign (it hosts again by itself) and grows its history, so that Bob's join takes a
    while and shows its progress. Bob's menu screens come first (the mods comparison and the Join list's recent hosts), then
    his join: the loading screen while the campaign arrives. Ann's host dialog stands before he connects. Once he is on
    the Avenger Ann launches a mission: Bob's drop-ship briefing while the host builds it, which names the operation
    GALLERY_OP in place of the host's random one."""
    shot = g.shot
    host = (load_fixture(f"{SOON}|@waitstrategy",
                         # a second after the map is up (earlier the game is still resuming and loses the new frames) and
                         # before the campaign hosts again, which opens a connection
                         f"1|@growhistory {HISTORY_KB}", f"{SOON}|@waitdrawn CoopHUDScreen 60", f"{SOON}|@hud", f"{SOON}|@galleryaddresses",
                         # the panel slides open and fills its list before a row takes a click
                         f"{SOON}|@coopbar open", "1.5|@clickrow CoopPlayersList 1", f"{SOON}|@waitdrawn CoopHostScreen 30",
                         shot("A", "host-dialog", 0.5), f"{SOON}|@closescreen CoopHostScreen",
                         f"{SOON}|@waitconn", f"{SOON}|@waitloaded 1")
            + SQUAD + [f"{SOON}|@launch MissionSource_GuerillaOp", f"{SOON}|@waittactical", f"{SOON}|@missionstart", f"{SOON}|@histinfo"])
    guest = [name_step("B"), "0.1|@remember 127.0.0.1 {port} 1 Ann", "0.1|@remember 192.168.1.20 7778 1 Dan",
             "0.1|@waitscreen UIFinalShell 60", f"{SOON}|@menurebuild", f"{SOON}|@gallerymods",
             f"{SOON}|@waitdrawn CoopModsScreen 30", shot("B", "mods-differ", SOON), f"{SOON}|@closescreen CoopModsScreen",
             f"{SOON}|@clickui CoopJoinButton", f"{SOON}|@waitdrawn CoopJoinScreen 30", shot("B", "join-recent", SOON),
             f"{SOON}|@closescreen CoopJoinScreen", f"{SOON}|@connect 127.0.0.1 {{port}}",
             f"{SOON}|@waitline Loading the campaign", shot("B", "loading-join", SOON), f"{SOON}|@gallerymission {GALLERY_OP}",
             # the briefing's own intro animation runs about a second after it is drawn
             f"{SOON}|@waitstrategy", f"{SOON}|@waitmapchange", f"{SOON}|@waitdrawn CoopBriefingStart 120",
             shot("B", "loading-launch", 2)]
    # Bob's copy starts once the history is grown: Ann's host dialog (which lists no guest yet) is shot while it boots, and
    # no connection may be open while the history grows. Signals pass over a connection, so Bob cannot wait for one.
    return Scenario({"A": host, "B": guest}, fixtures={"A": SOAK}, start_after={"B": ("A", "growhistory: history")},
                    apart=("B",), timeout=900, **PLAYER_VIEW)


def avenger(g: Gallery) -> Scenario:
    """Ann loads the 4-mission campaign and Bob joins it. Bob asks for control and Ann refuses (his notice), a long notice, then
    the player panel on both Avengers, closed and open: with two players, with four (Cleo and Dan are pretend), Ann's panel
    with Bob in a story movie, then with Central's voice line playing (the panel slides out of the portrait's way and back
    in). Last the co-op screen from the pause menu: Ann's with four players (her Co-op item clicked) and the hosting dialog
    over it, then Bob's (Enter on his Co-op item)."""
    shot = g.shot
    host = (load_fixture(*AVENGER_UP, f"{SOON}|@waitconn", f"{SOON}|@waitloaded 1", f"{SOON}|@waitprompt", f"{SOON}|@batonanswer no",
                         f"{SOON}|@coopbar closed", shot("A", "tag-2p", 1), f"{SOON}|@coopbar open", shot("A", "tag-2p-open", 1),
                         # the four players show on Bob's panel too: after his two-player shots
                         GO, f"{SOON}|@galleryplayers 4", f"{SOON}|@coopbar closed",
                         f"{SOON}|@waittag Co-op (4)", shot("A", "tag-4p", 1), f"{SOON}|@coopbar open",
                         shot("A", "tag-4p-open", 1), SIGNAL,
                         f"{SOON}|@waitactivity 1 watching a cutscene", f"{SOON}|@coopbar open", shot("A", "cutscene-wait", 1),
                         # Central's line last: the game plays it again about 20 s after ours, over the panel, so no portrait
                         # may be pending for the panel shots above
                         f"{SOON}|@galleryplayers 2", f"{SOON}|@waittag Co-op (2)", f"{SOON}|@coopbar closed", f"{SOON}|@narrative {CENTRAL_LINE}", shot("A", "tag-commlink", 1.5),
                         f"{SOON}|@coopbar open", shot("A", "tag-commlink-open", 1.5),
                         f"{SOON}|@waitundrawn UINarrativeCommLink 60", f"{SOON}|@hud",
                         # the panel slides back in once the portrait has gone
                         shot("A", "tag-commlink-after", 1.5),
                         # the pause menu pauses the world, and the harness's waits with it: fixed delays while it is open
                         f"{SOON}|@galleryplayers 4", f"{SOON}|@waittag Co-op (4)", f"{SOON}|@pausemenu", shot("A", "pause-coop", 1),
                         f"{SOON}|@pausepick Co-op", shot("A", "coop-screen-host", 1.5),
                         f"{SOON}|@coopaction dialog", shot("A", "coop-screen-dialog", 1.5),
                         f"{SOON}|@closescreen CoopHostScreen", f"{SOON}|@closescreen CoopLobbyScreen", f"{SOON}|@closescreen UIPauseMenu",
                         # Bob's lobby lists the two real players
                         f"{SOON}|@galleryplayers 2", f"{SOON}|@waittag Co-op (2)",
                         SIGNAL, f"{SOON}|@histinfo"))
    guest = ([name_step("B")] + JOIN + [f"{SOON}|@waitstrategy", f"{SOON}|@askbaton", f"{SOON}|@waittoast kept command",
             shot("B", "notice", SOON),
             f"{SOON}|@gallerytoast Cleo's mods differ: join refused (co-op mod version 1a2b3c4d, yours 5e6f7a8b)", shot("B", "notice-long", 1),
             f"{SOON}|@coopbar closed", shot("B", "tag-2p", 1), f"{SOON}|@coopbar open", shot("B", "tag-2p-open", 1), SIGNAL,
             # Ann's states first: her panel is the one that shows Bob in the movie. The movie comes before the notices so
             # that it is still on when Ann's panel is shot, whatever the notices take
             GO, f"{SOON}|@gallerycutscene 30",
             # the notices show three at a time: each text waits for room, so each gets its shot once it is drawn
             f"{SOON}|@gallerytoast Out of sync: loading the host's campaign", f"{SOON}|@waitnotice Loading the host", shot("B", "notice-sync", 1),
             f"{SOON}|@gallerytoast Bob is away: you play for them", f"{SOON}|@waitnotice play for them", shot("B", "notice-away", 1),
             f"{SOON}|@waitsignal 180", f"{SOON}|@pausemenu", f"{SOON}|@pausekey Enter Co-op", shot("B", "coop-screen-guest", 1.5),
             f"{SOON}|@closescreen CoopLobbyScreen", f"{SOON}|@closescreen UIPauseMenu"])
    return Scenario({"A": host, "B": guest}, fixtures={"A": SOAK}, apart=("B",), timeout=900, **PLAYER_VIEW)


def chat(g: Gallery) -> Scenario:
    """Ann's chat window on the Avenger: the input row open over two lines (pretend players 2 and 3), a line typed, the line sent.
    The window is Ann's own: no second copy."""
    shot = g.shot
    host = load_fixture(*AVENGER_UP, f"{SOON}|@gallerychat 2 The Armory is free", f"{SOON}|@gallerychat 3 On my way",
                        f"{SOON}|@chatopen", shot("A", "chat-input", 1),
                        f"{SOON}|@chattype Squad is ready, launching", shot("A", "chat-input-typed", 1),
                        f"{SOON}|@chatsend Squad is ready", shot("A", "chat-avenger", 1), f"{SOON}|@histinfo")
    return Scenario({"A": host}, fixtures={"A": SOAK}, timeout=900, **PLAYER_VIEW)


def armory(g: Gallery) -> Scenario:
    """Ann loads the 4-mission campaign and Bob joins it. Ann in the Armory: the OWNER spinner turned to Bob, two chat notices (the
    second a long line). A toast's notice is on screen when she opens the Armory (FROZEN_TOAST), and the first chat line
    takes its place. Bob follows her into it (the thin follow bar), then stops following. Ann opens Squad Select for a
    mission: her screen, and Bob's squad panel with its Open Squad Select button. Bob opens his own Squad Select from it
    and opens the loadout of one of his soldiers. Ann holds the batch of her next change, Bob equips another weapon: the
    change shows at once in the loadout and in the soldier's slot of his Squad Select while Ann's game has not taken it.
    Ann refuses his next change: it is undone on his screen at once, and its notice shows at the top."""
    shot = g.shot
    host = (load_fixture(*AVENGER_UP, f"{SOON}|@waitconn", f"{SOON}|@waitloaded 1",
                         f"{SOON}|@toast {FROZEN_TOAST}", f"{SOON}|@waittoast {FROZEN_TOAST}",
                         f"{SOON}|@armory 0", f"{SOON}|@listselect last", f"{SOON}|@input RIGHT", shot("A", "armory-owner", 1),
                         f"{SOON}|@gallerychat 2 Heading to the Armory too", shot("A", "chat-notice", 1),
                         f"{SOON}|@gallerychat 2 {LONG_CHAT}", f"{SOON}|@waitnotice I will finish the research", shot("A", "chat-notice-long", 1),
                         GO, f"{SOON}|@hud")
            + SQUAD + [f"{SOON}|AddItem {item} 1" for item in CHOSEN_WEAPONS] + OPEN_SQUAD_SELECT
            # Bob's change is held for longer than his shots take: it is not settled till they are all taken
            + [shot("A", "squad-select", 1), f"{SOON}|@squadowner 1 next", shot("A", "squad-owner-preview", 1),
               f"{SOON}|@squadowner 1 give", shot("A", "squad-give", 1.5), f"{SOON}|@dialogok",
               shot("A", "squad-given", 1.5),
               f"{SOON}|@sendfp", GO, f"{SOON}|@holdbatch {HOLD_SECONDS}", SIGNAL, GO,
               f"{SOON}|@refuseedit", SIGNAL, GO, f"{SOON}|@histinfo"])
    guest = ([name_step("B")] + JOIN + [f"{SOON}|@waitstrategy", f"{SOON}|@follow on", f"{SOON}|@waitscreen UIArmory_MainMenu 200",
             shot("B", "follow-bar", 1), SIGNAL, f"{SOON}|@follow off", f"{SOON}|@waitfp 600",
             shot("B", "squad-view", 1), f"{SOON}|@clickrow CoopSquadList button", f"{SOON}|@waitscreen CoopGuestSquadSelect 60",
             f"{SOON}|@waitlineup 120", shot("B", "guest-squadselect", SOON),
             f"{SOON}|@gsweapon {','.join(CHOSEN_WEAPONS)}", f"{SOON}|@waitscreen UIArmory_Loadout 30", shot("B", "guest-loadout", SOON),
             SIGNAL, GO, f"{SOON}|@fequip", shot("B", "guest-preview-loadout", 2), f"{SOON}|@closescreen UIArmory_Loadout", shot("B", "guest-preview", 2),
             f"{SOON}|@waitsquadedit 90", SIGNAL, GO,
             f"{SOON}|@gsweapon {','.join(CHOSEN_WEAPONS)}", f"{SOON}|@waitscreen UIArmory_Loadout 30", f"{SOON}|@fequip",
             f"{SOON}|@closescreen UIArmory_Loadout", shot("B", "guest-undone", 1), SIGNAL])
    return Scenario({"A": host, "B": guest}, fixtures={"A": SOAK}, apart=("B",), timeout=900, **PLAYER_VIEW)


def presence(g: Gallery) -> Scenario:
    """Ann loads the mission save (it hosts again by itself, in Ann's turn) and Bob joins the running mission: the launch wait,
    Ann's turn, Bob's chat. The mission resumes in Ann's turn: its counter shows from the start, for Ann and for Bob who
    joins it. In Ann's turn Bob sees her cursor on an ADVENT trooper, her planned move, her aim at the trooper and the
    notices of her Reload and Overwatch. Ann waits for Bob's shot of each before she goes on."""
    shot = g.shot
    host = (load_fixture(*MISSION_UP, f"{SOON}|@waitconn",
                         # Bob is still loading the map
                         shot("A", "wait-load", 1.5), f"{SOON}|@waitloaded 1", f"{SOON}|@waitcounter watches", shot("A", "turn-yours", 1),
                         # Ann's turn as Bob sees it: the cursor on the ADVENT trooper she looks at (no path shows over
                         # it: look), on a tile she can walk to (move), the trooper in the shot HUD (aim), her soldier
                         # reloading with her cursor held on his own tile (the ring over him carries no name, the state of
                         # turn-other; a cursor left to the mouse wandered off him in run
                         # 20261209-153957-test_gallery[presence]-8_q1egbi) and a second ability (the notices). Each ends
                         # with Bob's shot.
                         f"{SOON}|@dropunit AdvTrooperM1 alien 6 seen", f"{SOON}|@hoverunit owner:0 newest:AdvTrooperM1 60", GO,
                         f"{SOON}|@hovermove owner:0 6 60", GO,
                         f"{SOON}|@hoverstop", f"{SOON}|@lookshot shooter:owner:0", GO,
                         f"{SOON}|@cancelaim", f"{SOON}|@hoverunit shooter:owner:0 shooter:owner:0 20",
                         f"{SOON}|@useability shooter:owner:0 Reload shooter:owner:0", GO,
                         f"{SOON}|@useability newest:owner:0 Overwatch newest:owner:0",
                         GO, GO, f"{SOON}|@histinfo", first=(PER_PLAYER,)))
    guest = WATCH + [
             f"{SOON}|@waitpresence look", f"{SOON}|@lookmarks", shot("B", "presence-look", 1), SIGNAL,
             f"{SOON}|@waitpresence move", f"{SOON}|@lookmarks", shot("B", "presence-move", 1), SIGNAL,
             f"{SOON}|@waitpresence aim", f"{SOON}|@lookmarks", shot("B", "presence-aim", 1), SIGNAL,
             f"{SOON}|@waitpresence unit", shot("B", "turn-other", SOON), SIGNAL,
             f"{SOON}|@waitnotice Overwatch", shot("B", "presence-notice", 0.5), SIGNAL,
             f"{SOON}|@presskey H", f"{SOON}|@chatsend Moving up on the left", shot("B", "chat-mission", 1), SIGNAL,
             f"{SOON}|@histinfo"]
    return Scenario({"A": host, "B": guest}, fixtures={"A": TURNS}, apart=("B",), timeout=900, **PLAYER_VIEW)


def debrief(g: Gallery) -> Scenario:
    """Ann loads the mission save (in her turn) and Bob joins the running mission. Ann ends her turn at once: Bob's banner,
    then without it; Bob ends his turn and Ann wins the mission. Bob's mission summary, then on his Avenger his line-up
    with each card's player, his loot and rewards recap, and the wait line once he has ended them, while Ann waits for
    him at her own line-up."""
    shot = g.shot
    host = (load_fixture(*MISSION_UP, f"{SOON}|@waitconn", f"{SOON}|@waitloaded 1", f"{SOON}|@waitcounter watches",
                         f"{SOON}|@endturn", f"{SOON}|@waitmyturn", first=(PER_PLAYER,))
            + AFTER_ACTION_STOP
            + [f"{SOON}|@waitloaded 2", shot("A", "host-wait", 1.5),
               # Bob's end screens, then his wait line, while Ann's own end screens stand
               GO, f"{SOON}|@waitpostmission", f"{SOON}|@dismiss", f"{SOON}|@sendfp", f"{SOON}|@histinfo"])
    # no @waitwatching: Ann ends her turn at once, so Bob's replay state lasts under a second and a once-a-second wait misses it
    guest = [name_step("B"), *JOIN, f"{SOON}|@waittactical", f"{SOON}|@waitbanner YOUR TURN", shot("B", "banner", 0.5), f"{SOON}|@waitbannergone", shot("B", "banner-gone", 1),
             f"{SOON}|@endturn", f"{SOON}|@passturns", f"{SOON}|@waitdrawn CoopMissionSummaryView 300", shot("B", "summary", 1.5),
             f"{SOON}|@endscreen", f"{SOON}|@waitstrategy", f"{SOON}|@waitpostmission UIAfterAction", shot("B", "debrief", 1.5),
             f"{SOON}|@endscreen", f"{SOON}|@waitscreen CoopLootRecoveredView 60", shot("B", "loot", 1.5),
             f"{SOON}|@endscreen", f"{SOON}|@waitscreen CoopRewardsRecapView 60", shot("B", "recap", 1.5),
             f"{SOON}|@endscreen", f"{SOON}|@waitendscreens 30", shot("B", "debrief-wait", 1), SIGNAL, f"{SOON}|@histinfo"]
    return Scenario({"A": host, "B": guest}, fixtures={"A": TURNS}, apart=("B",), end_screens=True, timeout=900,
                    **PLAYER_VIEW)


# a foot there puts the soldier's body (80 wide, about 130 high above the foot) in the drop wait's box under the turn
# counter (x 1450 to 1906, y 286 to 424) wherever the camera brings it within UNIT_AT_PX (100) of it
UNIT_UNDER_BOX = (1700, 400)


def shared(g: Gallery) -> Scenario:
    """Ann loads the shared-turn mission save and Bob joins during the turn. Bob asks for the token and holds it with his
    cursor on a tile (Ann sees his marks next to her own soldier), Ann asks for it and queues; Bob moves and both end the turn;
    the next shared turn begins; Bob's game ends, and Ann's camera puts her selected soldier where the drop wait's box is."""
    shot = g.shot
    host = (load_fixture(*MISSION_UP, f"{SOON}|@waitconn", f"{SOON}|@waitloaded 1", f"{SOON}|@waitshared",
                         shot("A", "shared-running", 1),
                         # Bob holds the token, his cursor on a tile
                         GO, f"{SOON}|@tokenrequest", shot("A", "shared-queued", 1), f"{SOON}|@waitpresence move",
                         shot("A", "presence-shared", 1), SIGNAL,
                         f"{SOON}|@waittoken", f"{SOON}|@sharedready", f"{SOON}|@waitshared",
                         f"{SOON}|@waitturn 2", shot("A", "shared-start", 0.5), SIGNAL,
                         f"{SOON}|@waitline ago. Their soldiers wait", shot("A", "drop-wait", 1),
                         # the box moves at its next refresh (0.5 s) and slides in for 0.2 s
                         f"{SOON}|@galleryunitat {UNIT_UNDER_BOX[0]} {UNIT_UNDER_BOX[1]}", shot("A", "wait-left", 1),
                         f"{SOON}|@sendfp", f"{SOON}|@histinfo"))
    guest = WATCH[:-1] + [f"{SOON}|@waitshared", shot("B", "shared-running", 1), f"{SOON}|@tokenrequest", f"{SOON}|@waittoken",
             f"{SOON}|@hovermove owner:1 5 40", SIGNAL, GO,
             f"{SOON}|@move owner:1 4", f"{SOON}|@sharedready", f"{SOON}|@waitturn 2", shot("B", "shared-enemy", 0.5),
             f"{SOON}|@waitcounter SHARED TURN", shot("B", "shared-start", 1.5), GO, f"{SOON}|@quit"]
    return Scenario({"A": host, "B": guest}, fixtures={"A": SHARED_FIXTURE}, apart=("B",), timeout=900, **PLAYER_VIEW)


def check(result: RunResult, also: list[str], ignore: tuple[str, ...] = ()) -> None:
    """The run's own problems (RunResult.problems) and `also`, but the problems that start with a string of `ignore`: a
    copy that ends by quitting (@quit) has no "done" event and no final fingerprint."""
    found = [p for p in result.problems() if not p.startswith(ignore)]
    assert not found + also, f"{result.name}: logs in {result.outdir}\n  " + "\n  ".join(found + also)


GROUPS = {"modals": modals, "avenger": avenger, "chat": chat, "armory": armory, "presence": presence, "debrief": debrief,
          "shared": shared}


@pytest.mark.parametrize("group", list(GROUPS))
def test_gallery(play, group):
    # The states of one group (STATES). The mission groups need the fixtures of test_gallery_fixtures.
    gallery = Gallery(group)
    result = play(GROUPS[group](gallery))
    check(result, gallery.collect(result), ("B: did not finish",) if group == "shared" else ())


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
                                             "1|@waitmapchange", "1|@waitline left the campaign"])
    else:
        host = ([NAME_STEP["A"]] + HOST + ["1|@turnmode shared"] + SQUAD6 + LAUNCH
                + ["1|@waitmyturn", "1|@waitloaded 2", "1|@waitshared", "1|@histinfo", "2|@save", "1|@quit"])
        guest = ([NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitturn 1", "1|@waitshared", "1|@waitmapchange",
                                             "1|@waitline left the campaign"])
    result = play(Scenario({"A": host, "B": guest}, apart=("B",), timeout=1500))
    name = TURNS if kind == "turns" else SHARED_FIXTURE
    check(result, [] if result.logs["A"].count("save done") else ["A: no save"],
          ("A: did not finish", "B: did not finish"))
    fixtures.store(result, "A", name, {"missions": 1, "kind": kind})
