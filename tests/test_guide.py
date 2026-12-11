"""The screenshots of the player's guide (docs/guide/index.html): two copies on the game's shipped graphics settings
(Scenario.normal_graphics) with the players' main menu (Scenario.player_menu) play through the co-op screens a player
meets, and each "@shot" has a label. A run writes each labelled shot as <run folder>\\guide\\<label>.png; the guide's
images are picked from there. Each shot names the co-op texts and buttons it must draw (and those it must not),
checked from the lines its process logged after the shot (CoopContentTests.LogDrawn). The runs play on the lab's
first pair (first_pair), whose port is the game's default.

    uv run pytest -m guide -n 0
"""
import re
import struct
import zlib

import pytest

from coopkit.runner import RunResult, Scenario
from tests import ui_layout
from tests.test_follow import CUSTOMIZE, LONG_NAME, SHORT_NAME, SOLDIER, lockstep
from tests.test_join import EXTRA_MOD, NO_ANSWER, OPEN_ADDRESS_BOX
from tests.test_mission import GUEST_WINDOW_SHOWN, HOST_WINDOW_SHOWN, LAUNCH, NAME_STEP, OPEN_MISSION, REPLACED, SQUAD
from tests.test_strategy import BATON_RULES, GUEST, HOST, PER_PLAYER, rows_problems
from tests.test_tactical import SQUAD6

pytestmark = pytest.mark.guide

# the new campaign's opening alert, closed by class once it is up (@waitscreen: a new campaign's Avenger always opens
# one); a debug red screen can sit over it, and a second can stack (test_avenger_autosave)
CLOSE_ALERTS = ["1|@waitscreen UIAlert 60", "1|@closescreen UIAlert", "2|@screens", "1|@closescreen UIAlert"]
# a campaign large enough that the guest's join screen shows the transfer's progress for a few seconds
HISTORY_KB = 4300
# what a player's PC shows: the game's shipped graphics settings, its normal animation speed (Zip Mode off) and the
# main menu without the developer buttons
PLAYER_VIEW = dict(normal_graphics=True, player_menu=True, normal_speed=True)


@pytest.fixture(autouse=True)
def first_pair(monkeypatch):
    """The run leases the lab's first pair, whose host port is the game's default, 7778 (coopkit.lab.BASE_PORT): the
    shots show the port of the guide's examples, not the second pair's 7878."""
    monkeypatch.setenv("COOP_PAIR", "0")


def drawn(panel: str, screen: str, text: str) -> str:
    """The pattern of LogDrawn's line for a co-op text or button `panel` on `screen` that starts with `text` (each a
    regular expression)."""
    return rf"shot: drawn {panel} on {screen}: {text}"


# The co-op tag (always drawn while it shows) and the rows of the open panel (@coopbar open): a player's "tag name / state
# or activity", an action's "what it does / its button".
TAG = drawn("CoopTag", "CoopHUDScreen", "")
ROWS = drawn("CoopPlayerRow", "CoopHUDScreen", "")
CHAT = drawn("CoopPanelAction", "CoopHUDScreen", "CHAT")
# a toast: a notice on the Avenger and in a mission, the toast box on the main menu
TOAST = r"shot: drawn (?:CoopToastText on CoopHUDScreen|EventNotice on UIEventNotices): (?:Co-op |Join refused )?"
BANNER = drawn("CoopTurnBannerText", "UITurnOverlay", "")
WAIT = drawn("CoopWaitText", "CoopHUDScreen", "")
LOADING = drawn("CoopLoadingTitle", "CoopLoadingScreen", "")
STOP = drawn("CoopLoadingStop", "CoopLoadingScreen", "")
# a launch's and a return's screens: the game's drop-ship briefing and return flight, over the loading screen's black
# backdrop and its one line (the step)
BRIEFING_START = r"shot: shown CoopBriefingStart in the modal movie"
RETURN_FLIGHT = r"shot: shown CoopBriefingEnd in the modal movie"
TRIP_LINE = drawn("CoopLoadingTripLine", "CoopLoadingScreen", "")
COUNTER = drawn("CoopTurnCounter", "UISpecialMissionHUD", "")
FEED = drawn("EventNotice", "UIEventNotices", "")
FOLLOW = drawn("CoopPanelAction", "CoopHUDScreen", "FOLLOW ")
BAR = drawn("CoopFollowBarText", "CoopHUDScreen", "")
DIALOG = drawn("DialogTitle", "UIDialogueBox", "")
# the log lines that stand for one screenshot file: a @shot's, or a film's shot
SHOT_LINE = "CoopContent: shot taken"
FILE_LINE = re.compile(rf"{SHOT_LINE}|CoopFilm: film \d+ shot \d+")


class Shots:
    """The label of each @shot step of a scenario, per copy, in the order the copy runs them (a second process's
    steps after its first process's), and what each shot must draw."""

    def __init__(self):
        self.labels: dict[str, list[str]] = {}
        self.want: list[tuple[str, str, tuple[str, ...], tuple[str, ...]]] = []
        self.below: list[tuple[str, str, str, str]] = []

    def __call__(self, tag: str, label: str, delay: float = 1, shows: tuple[str, ...] = (),
                 hides: tuple[str, ...] = (), below: tuple[str, str] = ()) -> str:
        """The @shot step; `shows` are patterns of lines its process logs after the shot, `hides` patterns of lines
        it does not log there; `below` (BOX, PART): the shot draws the co-op box BOX and the game's part PART, and BOX's
        top is under PART's bottom."""
        self.labels.setdefault(tag, []).append(label)
        if shows or hides:
            self.want.append((tag, label, shows, hides))
        if below:
            self.below.append((tag, label) + tuple(below))
        # the caller's delay: a guide shot waits for what a player sees to be drawn
        return f"{delay}|@shot"

    def save(self, result: RunResult) -> list[str]:
        """Writes each copy's shots, in the order it took them, as <outdir>\\guide\\<label>.png. Returns the copies
        whose shot count differs from their labels (a run that stopped early takes fewer). A film (@film, see
        tests/test_clips.py) takes screenshot files between the shots: the copy's log says which file is a @shot's."""
        folder = result.outdir / "guide"
        folder.mkdir(exist_ok=True)
        problems = []
        for tag, labels in self.labels.items():
            files = [name for name in result.shots if name.startswith(f"{tag}-")]
            taken = FILE_LINE.findall(result.logs.get(f"{tag}1", "") + result.logs.get(tag, ""))
            if any(line != SHOT_LINE for line in taken):
                files = [name for name, line in zip(files, taken) if line == SHOT_LINE]
            if len(files) != len(labels):
                problems.append(f"{tag}: {len(files)} screenshots for {len(labels)} @shot steps")
            for label, name in zip(labels, files):
                (folder / f"{label}.png").write_bytes(png((result.outdir / name).read_bytes()))
        return problems

    def problems(self, result: RunResult) -> list[str]:
        """Each shot's `shows` patterns it does not draw and its `hides` patterns it draws, from the lines its process
        logged after that @shot (CoopContentTests.LogDrawn) up to the next one, its `below` boxes, and each shot's overlaps of co-op boxes,
        game parts and the selected unit (ui_layout checks 1-3). A restarted or rejoined copy's first process ("B1") logs before its second
        ("B")."""
        found = []
        blocks = {tag: (result.logs.get(f"{tag}1", "") + result.logs.get(tag, "")).split("CoopContent: shot taken")[1:]
                  for tag in self.labels}
        for tag, label, shows, hides in self.want:
            n = self.labels[tag].index(label)
            text = blocks[tag][n] if n < len(blocks[tag]) else ""
            found += [f"{tag} {label}: draws nothing like {p!r}" for p in shows if not re.search(p, text)]
            found += [f"{tag} {label}: draws {p!r}" for p in hides if re.search(p, text)]
        for tag, label, box_name, part_name in self.below:
            n = self.labels[tag].index(label)
            boxes = [box for shot in ui_layout.parse(blocks[tag][n] if n < len(blocks[tag]) else "") for box in shot.boxes]
            box = next((b for b in boxes if b.origin == "coop" and b.name == box_name), None)
            part = next((b for b in boxes if b.origin == "game" and b.name == part_name), None)
            if box is None or part is None:
                found.append(f"{tag} {label}: draws {box_name}={box} and {part_name}={part}, not both")
            elif box.y < part.bottom:
                found.append(f"{tag} {label}: {box} starts above the bottom of {part}")
        for tag, labels in self.labels.items():
            for label, text in zip(labels, blocks[tag]):
                found += [f"{tag} {label}: {problem}" for problem in ui_layout.check_text(text, (1, 2, 3))]
        return found


def png(bmp: bytes) -> bytes:
    """The PNG of an uncompressed 24- or 32-bit BMP (the game's console "shot"), each row with PNG's Sub filter."""
    offset, = struct.unpack_from("<I", bmp, 10)
    width, height, _, bits = struct.unpack_from("<iiHH", bmp, 18)
    step = bits // 8
    stride = (width * step + 3) & ~3
    rows = []
    for y in range(abs(height)):
        start = offset + (abs(height) - 1 - y if height > 0 else y) * stride    # a positive height is bottom-up
        row = bmp[start:start + width * step]
        rgb = bytearray(width * 3)
        rgb[0::3], rgb[1::3], rgb[2::3] = row[2::step], row[1::step], row[0::step]
        sub = bytes(rgb[:3]) + bytes((a - b) & 0xFF for a, b in zip(rgb[3:], rgb))
        rows.append(b"\x01" + sub)

    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", width, abs(height), 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
            + chunk(b"IEND", b""))


def test_guide_hosting(play):
    # The host (Ann) starts a campaign, opens the pause menu on the Avenger, picks Co-op, and clicks HOST CO-OP on the
    # co-op screen (its lobby has Ann's row only, not hosting): the hosting dialog shows "Waiting for
    # players", the addresses guests join at, the copy button named for this PC's address and "Invite a Steam friend"
    # (never clicked: Steam's window shows the account's friends). The dialog shows the guide's example address
    # (@localaddress): the engine gives the lab PC's first address, which is WSL's. The copy button reads Copied, then
    # its label again (@hostcopied: a click would change the clipboard of the PC's user). Closed, the panel's HOST
    # ADDRESS row opens it again.
    # The guest (Bob), on the main menu with one mod more than the host, clicks JOIN CO-OP in the menu: its recent
    # hosts (it joined the host before: @remember, as a run starts with no remembered hosts), then the address box. A
    # host name opens the warning with an example. An address nobody answers at shows the joining screen with its
    # no-answer hint after 20 s; with a give-up of 30 s the join then ends with the no-answer dialog. Then the guest
    # joins the host through the box, and the host refuses it for the extra mod: the guest's dialog lists the mod, and
    # the host's toast names the guest, whose name stays out of the host's player panel.
    shot = Shots()
    lobby = "CoopLobbyScreen"
    host_screen = "CoopHostScreen"
    copy_button = drawn("CoopHostFirst", host_screen, "")
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
        + ["2|@hud", "1|@pausemenu", shot("A", "pause-coop", 2, shows=(drawn("CoopPauseItem", "UIPauseMenu", "Co-op"),)),
           "1|@pausepick Co-op",
           shot("A", "coop-screen", 2, shows=(
               drawn("CoopLobbyTitle", lobby, r"CO-OP / Host to let friends join this campaign\."),
               drawn("CoopLobbyPlayer0", lobby, r"Ann \(you\) \| not hosting"),
               drawn("CoopLobbyAction0", lobby, "HOST CO-OP"),
               drawn("CoopLobbyClose", lobby, "Close")), hides=(drawn("CoopLobbyPlayer1", lobby, ""),)),
           "1|@port {port}", "1|@localaddress 192.168.1.20", "1|@coopaction host", "2|@hostcopied",
           shot("A", "host-copied", 0.5, shows=(copy_button + "Copied",)),
           shot("A", "host-dialog", 3, shows=(
               drawn("CoopHostTitle", host_screen,
                     r"HOSTING CO-OP / Friends click JOIN CO-OP on the main menu and enter one of these addresses\."),
               drawn("CoopHostJoined", host_screen, "Waiting for players"),
               # the address ends its row, with no ", or your Wi-Fi"; the rows of an address this PC lacks read "not found"
               drawn(r"CoopHostRow\d", host_screen, r"Same network \| 192\.168\.1\.20:7778\s*(?:\n|$)"),
               drawn(r"CoopHostRow\d", host_screen, r"Tailscale \| not found"),
               drawn(r"CoopHostRow\d", host_screen, r"Internet \| your public IP"),
               copy_button + "Copy same-network address",
               # a new host's default: shared turns
               drawn("CoopHostTurns", host_screen, "Mission turns < Shared >"),
               drawn("CoopHostTurnsHelp", host_screen, r"Shared: everyone acts in one turn\."),
               drawn("CoopHostSteam", host_screen, "Invite a Steam friend"),
               drawn("CoopHostClose", host_screen, "Close"))),
           "1|@closescreen CoopHostScreen",
           # hosting: the panel's Host address row opens the dialog again
           "3|@coopbar open",
           shot("A", "host-address", 2, shows=(TAG + r"Co-op \(1\)", drawn("CoopPanelAction", "CoopHUDScreen", "HOST ADDRESS")),
                hides=(r"shot: drawn CoopHost\w+ on CoopHostScreen", r"shot: drawn \w+ on (UIPauseMenu|CoopLobbyScreen)")),
           "1|@coopbar closed", "1|@waitrefused", "1|@waittoast mods differ: join refused",
           # the refused guest is no player of the campaign: the tag counts the host only
           "3|@coopbar open",
           shot("A", "mods-refused", 0.5, shows=(TOAST + "Bob's mods differ", ROWS + r"Ann \(you\) /"),
                hides=(ROWS + "Bob", TAG + r"Co-op \(2\)")),
           "1|@waitguests 0", "1|@histinfo"],
        # the main menu's shell map and bar come up about 30 s after the start
        "B": [NAME_STEP["B"], "1|@remember 127.0.0.1 {port} 1 Ann", "30|@menurebuild",
              shot("B", "main-menu", 8, shows=(drawn("CoopJoinButton", "UIFinalShell", "JOIN CO-OP"),)),
              "1|@clickui CoopJoinButton",
              shot("B", "join-recent", 2, shows=(
                  drawn("CoopJoinTitle", "CoopJoinScreen",
                        r"JOIN CO-OP / Click a host you joined before, or enter an address\."),
                  drawn("CoopRecentHost0", "CoopJoinScreen", r"Ann\s+(?:today|yesterday|\d+ \w+ ago) \| 127\.0\.0\.1:\d+"),
                  drawn("CoopJoinAddress", "CoopJoinScreen", "Enter an address"),
                  drawn("CoopJoinCancel", "CoopJoinScreen", "Cancel"))),
              "1|@clickui CoopJoinAddress",
              shot("B", "join-address", 2, shows=(drawn("InputTitle", "UIInputDialogue", r"Host address \(IP or IP:port\)"),)),
              "1|@inputaccept host.example.com",
              shot("B", "join-bad-address", 2, shows=(
                  DIALOG + "Host address", drawn("DialogText", "UIDialogueBox",
                                                 r"That is not an IP address\. Example: 192\.168\.1\.20:7778"))),
              "1|@dialogcancel", "1|@joinretryseconds 30", f"3|@inputaccept {NO_ANSWER}",
              # the screen's 20 s no-answer hint, then the shot a few seconds on, before the 30 s give-up
              "1|@waitloading No answer yet",
              shot("B", "join-noanswer", 3, shows=(
                  LOADING + "JOINING A CAMPAIGN",
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", r"\W*Contacting the host"),
                  drawn("CoopLoadingNoAnswer", "CoopLoadingScreen", r"No answer yet\. Check the address\."),
                  STOP + "Cancel")),
              "1|@waitdialog no answer from the host",
              shot("B", "join-gaveup", 1, shows=(DIALOG + "Co-op: no answer from the host",), hides=(LOADING,)),
              "1|@dialogcancel", "1|@joinretryseconds 300"] + OPEN_ADDRESS_BOX
        + ["2|@inputaccept 127.0.0.1:{port}", "1|@waitrefused",
           shot("B", "mods-differ", 2, shows=(
               drawn("CoopModsTitle", "CoopModsScreen", "MODS DO NOT MATCH / Your game and the host's game need the same mods"),
               drawn("CoopModsBody", "CoopModsScreen", r"Install or turn off the listed mods, then restart the game and join again\."),
               drawn("CoopModsYouHaveLabel", "CoopModsScreen", "YOU HAVE, THE HOST LACKS"),
               drawn(r"CoopModsYouHave\d", "CoopModsScreen", EXTRA_MOD),
               drawn("CoopModsOk", "CoopModsScreen", "OK")), hides=(r"shot: drawn \w+ on UIDialogueBox",)),
           "1|@closescreen CoopModsScreen", "1|@netinfo"],
    }, extra_mods={"B": [EXTRA_MOD]}, apart=("B",), timeout=900, **PLAYER_VIEW))
    result.check({
        "A": ["host dialog: address 192.168.1.20 (network) port 7778", "host dialog: Steam button Switch",
              "join refused, partner's mods differ"],
        "B": ["main menu: JOIN CO-OP item added", "join: not an IPv4 address: host.example.com",
              f"guest: gave up joining {NO_ANSWER} after 30 s", "the host refused the join: mods differ:"],
    }, also=shot.save(result) + shot.problems(result))


def test_guide_campaign(play):
    # One campaign from the join to the return to the Avenger after a mission; Ann hosts, Bob joins.
    # Avenger: the guest joins a 4 MB campaign (the join screen's progress). It opens research without control: the
    # host keeps control, then hands it over on the second request; the host takes it back while the guest's research
    # is open. The host chats and opens a soldier's Armory screen (its owner's name), the guest the soldier list (the
    # owners' names) and the pause menu (Save, Load Game and Change Difficulty greyed). The guest starts a scan on the
    # Geoscape without control: the scan asks, runs once the host hands control over, and the guest stops it.
    # Launch: the host opens the mission and lines up the squad in Squad Select (the line of slots); the guest asks for
    # control there, so the host launches only after its answer. The guest's game dies during the launch, after the
    # shot of its loading screen, before it gets back to the host, so the host's first turn waits for it
    # (CoopTacticalRuleset.StartHoldKind: not back since the map's build) and its soldiers wait the launch wait.
    # Round 1: the launch wait's box shows over the held map. A test toast shows once the host's soldier panel and
    # ability bar are up (toast-hud; it waits for its toast, as the host can show "Bob dropped" first when the guest
    # reached the mission): the toast's spot in a mission, checked by eye (clear of the selected soldier's flag, the
    # ability bar and the shot HUD) and by the overlap checks of ui_layout. The host presses Start without them: its
    # YOUR TURN shows with the notice that it plays the guest's soldiers (launch-started: the notice's spot above the
    # banner). The host plays the guest's soldiers; then the guest starts again and joins the running mission as a
    # watcher.
    # Round 2: the host moves and pings while the guest watches; the guest holds its hand-over ack 6 s, so the host
    # shows "Handing the turn to". The host watches the guest's turn: the banner names the guest, the guest's selected
    # soldier carries a ring on the map (the log's "marks: Bob look"), then the guest selects the soldier it reloads with
    # and the host gets a notice for that Reload. In its turn the guest presses Tab with the mouse on
    # a host soldier (no toast) and clicks it (the toast names the host), and sends a chat line with its key (H).
    # Round 3: the host wins the mission; the guest sees its mission summary, then the host's return to the Avenger.
    # Back on the Avenger the guest ends its post-mission screens, then its copy goes out of sync (@breaksync, as in
    # test_resync): the host's next batch shows it, and the host sends its campaign again. The screens the guest ended
    # do not come back with that reload (its log holds "line-up: up for mission" once). The host's Avenger shows
    # its rooms, not the cap the after-action cinematic shows over them. The barrier (@syncfp, @waitsynced) waits 20 s
    # after the return: the frames the host's game writes in its first seconds on the Avenger reach a guest still in
    # sync, and the host's own batch starts the resync.
    shot = Shots()
    chat = "Moving up on the left"
    # MeetAllFactions: the Avenger's starting site, the Resistance HQ, can be scanned once its faction has met XCOM
    # (XComGameState_Haven.CanBeScanned). Its new-soldier alerts and their intro movies are clicked away before the
    # host hosts.
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|MeetAllFactions 1", "2|@alerts all 180", "1|@hud", "1|@screens",
               f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", PER_PLAYER, "1|@waitconn", "1|@waitloaded 1"] + SQUAD + [REPLACED]
            # the guest's research, twice: kept, then handed over; the host takes control back
            + ["1|@waitprompt", shot("A", "baton-prompt", 2, shows=(DIALOG + r"Hand over command\?",)),
               # the guest shoots its wait and the answer in these 6 s; no host step sees its shots
               "6|@batonanswer no", "1|@waitprompt", "6|@batonanswer yes", "6|@batonreq", "1|@waitbaton",
               # chat (the key H) and soldier owners
               "5|@input KEY_H",
               shot("A", "chat-input", 2, shows=(HOST_WINDOW_SHOWN,)),
               "1|@chatsend Squad is ready - launching soon", "3|@armory 0",
               shot("A", "armory-owner", 3, shows=(drawn("CoopOwnerRow", "UIArmory_MainMenu", "OWNER < ANN >"),),
                    # the chat window hides over the Armory with its backing, though its line is younger than 8 s
                    hides=(r"shot: box coop CoopChatBacking box ",)), "1|@hud",
               # the guest's scan; then the Geoscape, where the host opens the mission
               "1|@waitprompt", "12|@batonanswer yes", "10|@batonreq", "1|@waitbaton", "1|@geoscape", "10|@screens"]
            + OPEN_MISSION
            + [shot("A", "squad-select", 2, shows=(
                   drawn(r"CoopSlotOwner\d", "UISquadSelect", "< ANN >"),
                   drawn(r"CoopSlotOwner\d", "UISquadSelect", "< BOB >")),
                    hides=(r"shot: box coop CoopChatBacking box ",)),
               "1|@sendfp", "1|@waitprompt", "1|@batonanswer yes", "3|@screens",
               "2|@tagsquad", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0",
               "1|@waittactical", "1|@missionstart",
               # round 1: the host's first turn waits for the guest with the launch wait's box, then the host presses
               # Start without them. The toast and the box show at CoopHUDScreen's next refresh (0.5 s) and slide in
               # for 0.2 s; the shot's own wait for the red screens it closes takes a second more, all within the
               # banner's 3 s (CoopTurnBannerPanel.BANNER_SECONDS)
               "1|@waitline is loading the mission (", "0.1|@toast Toast spot check",
               "0.1|@waittoast Toast spot check",
               shot("A", "toast-hud", 0.5, shows=(TOAST + "Toast spot check", WAIT + r"Bob is loading the mission \("),
                    hides=(BANNER,)),
               # Central speaks during the hold, as the mission's first line can: the box docks under his portrait
               # (CoopTurnCounter.BottomY), which covered the end of its text in run
               # 20261209-170507-test_guide_campaign-szub0ehl. The line loads before it shows: 3 s after it was asked
               # for, the portrait was up in run 20261209-175309-test_guide_campaign-ab1h8cau and not yet in
               # 20261209-180630-test_guide_campaign-l5_n2tvd
               f"8.5|@narrative {TACTICAL_LINE}", "1|@waitdrawn UINarrativeCommLink 60",
               shot("A", "launch-wait", 1.5, shows=(
                   WAIT + r"Bob is loading the mission \(\d+:\d\d so far\)\. Their soldiers wait for them\.",
                   drawn("CoopStartWithoutButton", "CoopHUDScreen", "Start without Bob")), hides=(BANNER, TOAST),
                    below=("CoopWaitBox", "CommLink")),
               "1|@clickui CoopStartWithoutButton", "1|@waittoast play for them",
               shot("A", "launch-started", 0.5, shows=(TOAST + r"Bob is away You play for them", BANNER + "YOUR TURN",
                                                     COUNTER + r"YOUR TURN /\s+/ -"),
                    hides=(WAIT,)),
               "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "2|@endturn",
               # round 2: the host's own soldiers, once the guest watches; then the guest's turn. The ping waits for
               # the toast that the guest is back to go (a notice stays 10 s: the ping shot hides it). The waits for the
               # guest's return come before the host's turn: the guest can be back during a long alien turn, and its
               # toast gone before the turn (run 20261211-025241-test_guide_campaign-fxymzyb4). The ping goes on the
               # tile of the soldier the camera follows: CoopPing pings where the PC's mouse points, which run
               # 20261207-220454-test_guide_campaign-2srhduic put off screen (test_mission runs CoopPing itself)
               "1|@waitjoins 2", "1|@waitloaded 2", "1|@waittoast is back", "1|@waitmyturn",
               # the returned guest's camera and HUD come up before the move its ping shot follows
               "11|@move owner:0 4", "1|@pingat owner:0",
               shot("A", "ping", 1, shows=(drawn("CoopPing", "UIWorldMessageMgr", "Ann colour=FDCE2B"),
                                           "shot: ping spot on screen=true: Ann"), hides=(TOAST,)),
               "3|@move owner:0 4", "2|@endturn",
               "1|@waitline Handing the turn to", shot("A", "handing", 0.5, shows=(WAIT + "Handing the turn to Bob",)),
               "1|@waitpresence look",
               # Bob's first look can come with his banner (3 s): the shot waits for the banner to go
               shot("A", "watch", 3.5, shows=(COUNTER + r"BOB'S TURN / You watch / -",), hides=(BANNER,)),
               "1|@waitnotice Reload", shot("A", "watch-feed", 0.3, shows=(FEED + r"Reload Bob\W+\w+",)),
               "1|@waitmyturn", "1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1",
               # the guest gets back to the Avenger and shoots its return before the resync starts
               "2|@dismiss", "20|@syncfp", "3|GiveResource Supplies 10", "1|@waittoast Resending the campaign",
               shot("A", "resync-host", 0.3, shows=(TOAST + r"Resending the campaign to .+",),
                    hides=(drawn("AvengerCap", "UIAvengerHUD", ""),)),
               "1|@waitresync 1", "1|@sendfp", "1|@histinfo"])
    guest = ([NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waitline Loading the campaign",
              shot("B", "join-receiving", 1, shows=(
                  LOADING + "JOINING ",
                  # a done step ends in the check "[x]", the current and later steps in "[ ]"; the current step is drawn in cyan
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", r"Contacting .+ \[x\]"),
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", r"Loading the campaign\.\.\. \[ \]"),
                  r"shot: box coop CoopLoadingSteps#1 row .*html=<font color='#9ACBCB'>.*Loading the campaign",
                  STOP + "Cancel")),
              # @waitstrategy passes under the loading movie; research opens once the Avenger and its HUD are up
              "1|@waitstrategy", "7|@open research", "3|@waittoast kept command",
              shot("B", "baton-kept", 0.5, shows=(TOAST + ".*[Kk]ept command",)),
              "3|@open research", "1|@waitbaton",
              shot("B", "baton-mine", 3, shows=(r"shot: screens .*UIChooseResearch",), hides=(TAG, ROWS)),
              "1|@waitgrantreq",
              # the research screen is no screen the tag shows over: the notice about the request waits for it to close
              shot("B", "baton-requested", 1, shows=(r"shot: screens .*UIChooseResearch",), hides=(TAG, TOAST)),
              "2|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@hud",
              shot("B", "chat-received", 7), "2|@barracks",
              shot("B", "barracks", 3, shows=(drawn("CoopOwnerTag", "UIPersonnel_Armory", "Ann"),
                                              drawn("CoopOwnerTag", "UIPersonnel_Armory", "Bob"))), "1|@hud",
              "1|@pausemenu",
              shot("B", "save-greyed", 2, shows=tuple(drawn("DisabledItem", "UIPauseMenu", item)
                                                      for item in ("Save Game", "Load Game", "Change Difficulty"))),
              "1|@closescreen UIPauseMenu",
              # the guest stops its scan as a player does (the scan key again), before game days pass on its clock
              "1|@geoscape", "10|@scankey", shot("B", "geo-asking", 1), "1|@waitbaton", "2.5|@scankey",
              "1|@waitnobaton", "2|@hud",
              "1|@waitfp 600", "1|@ask", "1|@waitmapchange", "1|@waitdrawn CoopBriefingStart 120",
              shot("B", "launch-loading", 3, shows=(BRIEFING_START, TRIP_LINE + r"\S"), hides=(LOADING,))])
    rejoin = ([NAME_STEP["B"], "1|@holdack 6", "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn",
               shot("B", "turn-guest", 0.5, shows=(BANNER + "YOUR TURN", COUNTER + r"YOUR TURN / Ann watches / -")),
               "1|@cyclesoldier owner:0", "1|@clicksoldier owner:0",
               shot("B", "soldier-click", 2, shows=(TOAST + "Ann Moves this soldier on their turn",)),   # the notice draws about 1 s after its toast
               "2|@move owner:1 4", "1|@presskey H",
               f"1|@chatsend {chat}", shot("B", "chat-mission", 0.5, shows=(GUEST_WINDOW_SHOWN,)),
               # the reload's animation plays in the guide's view before the turn ends. The return's briefing draws
               # first on the mission map, during the leave's pause: the wait and the shot run on the transit map
               # (run 20261211-005805-test_guide_campaign-lj642kql shot the transit map's first frame)
               "2|@clicksoldier owner:1", "1|@useability owner:1 Reload owner:1", "5|@endturn", "1|@passturns",
               "0.2|@waitmapchange", "1|@waitdrawn CoopBriefingEnd 300",
               shot("B", "return-loading", 2, shows=(RETURN_FLIGHT, TRIP_LINE + r"\S"), hides=(LOADING,)),
               "1|@waitstrategy", "1|@waitendscreens 300",
               "1|@waitlinegone reviewing the mission", "1|@waitsynced", "1|@breaksync",
               "1|@waittoast Out of sync: loading",
               shot("B", "resync-guest", 0.3, shows=(TOAST + r"Out of sync:? [Ll]oading the host's campaign",)),
               "1|@waitfp", "1|@histinfo"])
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin},
                           start_after={"B": ("A", "the host pressed Start without them after")},
                           desync=("B",), timeout=2400, **PLAYER_VIEW))
    result.check({
        "A": ["baton prompt answered: keep it", "baton prompt answered: hand it over", "Start without them pressed",
              "player 1: the host pressed Start without them after",
              "status line: Handing the turn to", f"chat Player 2: {chat}", "ping from player 0 (Ann)"],
        "B1": ["pause menu: save disabled on co-op client", "pause menu: load and difficulty disabled on co-op client"],
        "B": ["turn banner: YOUR TURN (player 1)", "ping from player 0 (Ann)", "presskey H runs: CoopChat",
              "mission loading: begin (back to the Avenger)", "debrief: post-mission screens ended after the",
              "resync done: in sync"],
    }, match={"A": [r"CoopPresence: marks: Bob look unit \d+", r"notice shown: Reload / Bob\W+\w+"],
              "B": [r"useability Reload source=\d+ .*submitted=true"]},
        also=shot.save(result) + shot.problems(result)
        + ([] if result.logs.get("B", "").count("line-up: up for mission") == 1
           else ["B: the line-up came up again after the player ended it and the resync reloaded the Avenger"]))


def test_guide_drops(play):
    # The guest's (Bob's) game dies in its own turn and starts again: the host (Ann) waits for it in one box with Take
    # over now, presses the button while the guest loads the mission, and plays its soldiers in round 1. The host
    # conceals its squad at its round-2 YOUR TURN. The "Bob is back" toast, a notice for 10 s (CoopToastPanel), covers the
    # SQUAD CONCEALED label, which the HUD draws for a few seconds from the concealment, so the host conceals 11 s after
    # the toast shows. The toast comes once the guest's mission load ends, which the host started in its round-1 turn:
    # 0.2 s after the round-2 banner in run 20261207-080241-test_guide_drops-1dy9hoa9, 2.0 s after it in run
    # 20261207-105711-test_guide_drops-zjccg_y2, whose shot 11 s after the banner still drew it. Then the host
    # saves and quits: the guest sees the host leave, with Stop waiting. The host starts again, opens the Load screen
    # (the co-op tag), loads the newest save and hosts again by itself; the guest rejoins and plays its turn.
    shot = Shots()
    take_over = drawn("CoopTakeOverButton", "CoopHUDScreen", "Take over now")
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waitline ago. Their soldiers wait",
        shot("A", "drop-wait", 0.5, shows=(
            WAIT + r"Bob dropped \d+:\d\d ago\. Their soldiers wait for them\.", take_over), hides=(TOAST,)),
        "1|@waitline is loading the mission (",
        shot("A", "drop-loading", 0.5, shows=(
            WAIT + r"Bob is loading the mission \(\d+:\d\d so far\)\. Their soldiers wait for them\.", take_over)),
        "0.5|@clickui CoopTakeOverButton", "1|@waittoast play for them",
        shot("A", "drop-takeover", 0.5, shows=(TOAST + r"Bob is away You play for them",)),
        # the "is back" toast fades before the turn's shot, which must not show it
        "1|@waitmyturn", "2|@endturn", "1|@waitbanner YOUR TURN", "0|@waittoast is back", "11|@conceal",
        shot("A", "turn-host", 1, hides=(TOAST,)),
        "1|@waitmyturn", "1|@waitloaded 3", "2|@save", "1|@quit"]
    # the runner kills B at its last step's "done": 6 s into its own first turn
    guest = [NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@move owner:1 4", "6|@groups"]
    rejoin = [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmapchange",
              "1|@waitline left the campaign",
              shot("B", "host-left", 4, shows=(LOADING + r"\S.* LEFT", STOP + "Stop waiting",
                                               drawn("CoopLoadingMission", "CoopLoadingScreen", r"\S.* left the campaign"))),
              "1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"]
    restart = [NAME_STEP["A"], "1|@port {port}", "2|@loadscreen", shot("A", "load-screen", 5), "1|@loadscreenpick {saved}",
               "1|@waittactical", "1|@waitscreen CoopHostScreen 120", "1|@closescreen CoopHostScreen",
               "1|@waitmyturn", "1|@waitloaded 1", "2|@endturn", "1|@waitmyturn", "2|@endturn",
               "1|@sendfp", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin}, restart={"A": restart},
                           timeout=1800, **PLAYER_VIEW))
    result.check({
        "A1": ["Take over now pressed", "conceal: squad concealed before="],
        "A": ["loadscreen pick entry=", "host: co-op campaign loaded on a mission: hosting again"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)",
              " left the campaign; You rejoin when"],
    }, match={"A": [r"load screen: tagged save_[^:\r\n]+: [^\r\n]*\| CO-OP "]},
        also=shot.save(result) + shot.problems(result))


def test_guide_cutscene(play):
    # Ann hosts, Bob joins, and Ann wins the first mission. Back on the Avenger, the first mission's story movie waits
    # for Bob to reconnect, then plays on both machines at one moment (CoopSharedMovie). Bob presses Escape 10 s in: his
    # movie ends, and he waits on a black screen that names Ann until her movie ends. The run keeps its cutscenes.
    shot = Shots()
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission", "1|@waitloaded 3", "2|@dismiss",
        "1|@waitmovieover", "1|@sendfp", "1|@histinfo"]
    guest = [NAME_STEP["B"]] + GUEST + [
        "1|@waittactical", "1|@waitstrategy", "1|@waitscreen CoopMovieWaitScreen 600",
        shot("B", "cutscene-wait", 2,
             shows=(drawn("CoopMovieWaitText", "CoopMovieWaitScreen", r"Ann is still watching the cutscene\."),)),
        "1|@waitmovieover", "1|@waitfp 600", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, keys=[("B", "CIN_TP_WelcomeResistance starts here in", 10, "escape")],
                           timeout=1500, cutscenes=True, **PLAYER_VIEW))
    result.check(also=shot.save(result) + shot.problems(result))


# a line of Central's that the game plays over the Avenger with his portrait (UINarrativeCommLink, top right)
CENTRAL_LINE = "X2NarrativeMoments.Strategy.Central_Support_No_Supply_Income"
# Central's line on a sighted ADVENT trooper: his portrait at the top right of a mission, where the wait box docks
TACTICAL_LINE = "X2NarrativeMoments.TACTICAL.AlienSitings.T_Central_AlienSightings_AdvTrooperM1"
COMMLINK = r"shot: shown UINarrativeCommLink in the 2D movie"


def control_rows_problems(tag: str, clip) -> list[str]:
    """tests.test_strategy.rows_problems over a film's own handover: the log of the filming process from the last
    Control box line before the film began to the film's end. The player panel's rows change with the Control box at
    every handover of the run, but only the film's is the clip's check."""
    before = clip.log.rfind("CoopCampaign: control box: Command:", 0, clip.begins)
    start = clip.log.rfind("\n", 0, before) + 1 if before >= 0 else clip.begins
    end = clip.log.find("CoopFilm: film 1 ends", clip.begins)
    return rows_problems(tag, clip.log[start:end if end >= 0 else len(clip.log)])


def test_guide_avenger_hud(play):
    # The Avenger's co-op controls on a new campaign; Ann hosts, Bob joins. One session carries the shots of the old
    # test_guide_layout, test_guide_squad_lend and test_clips_control besides this test's own. In order:
    # 1. Layout (test_guide_layout): the Avenger while Central talks, on the host and on the guest (layout-central-host,
    #    layout-central-guest: his portrait under the resource bar), and the host's Armory soldier screen
    #    (layout-armory-host: the soldier header). COOP_NORMAL_SIZE=1920x1080 takes the same shots at 1080p. The
    #    narrative's queued line is checked on both copies. The host's signal holds the guest until the host is done,
    #    so the guest asks only after the host waits for the prompt.
    # 2. The co-op tag and panel: the guest closes the panel with the key C and opens it again; the host's tag hides over
    #    the Armory. The guest asks for control: the prompt opens on the host, which hands control over, and the
    #    guest's notice says it has control. The guest opens research; the host takes control, which waits for the
    #    guest's research screen to close. The panel holds the Chat row. The host starts research: the guest's notices
    #    show the line, and its panel has a Follow row. The guest's pause menu pauses its world: the tag, the panel and
    #    the Follow row hide at once, and the HUD's GeoTick waits until the menu closes (this test's own shots).
    # 3. The ask-control GIF (test_clips_control; its cuts are CONTROL_GIFS in tests/test_clips.py): Bob asks for control
    #    again (the panel's ASK FOR CONTROL row, which then reads Asked...); Ann's game asks her (Hand over
    #    control?) and she hands it over; Bob's toast says he has control. Both copies film (no @shot runs while a film
    #    does: two shots of one frame make one file); the GIF cuts from Bob's screen to Ann's and back. Bob signals
    #    Ann before he asks, so her film is running when the prompt opens. Ann's player panel and Bob's say who has
    #    control as the Control box changes (control_rows_problems, over this handover). Then Ann takes control back.
    # 4. Squad lend (test_guide_squad_lend; test_squad_lend's steps): the squad has six soldiers, three each (Squad
    #    Size II): the guest's squad panel lists the squad in rows, with a Loadout button on each of the guest's
    #    three, and the panel's FOLLOW row applies (squad-view). A click on the first button opens that soldier's
    #    loadout, and the host's Squad Select waits under the lend dialog with Take control back (squad-lend). The
    #    guest equips another utility item and closes the loadout: control goes back to the host.
    # The guide's shots: layout-central-host, layout-armory-host, layout-central-guest, control-host, armory-hidden,
    # control-prompt, control-take, control-deferred, control-back, players-shown, players-hidden, players-back,
    # control-arrives, control-asked, feed-live, pause-hides, squad-view, squad-lend; the README's GIF: ask-control.
    from tests.test_clips import CONTROL_GIFS, Films    # tests/test_clips.py imports this module

    shot = Shots()
    film = Films()
    row = r"CoopSquadRow\d"
    you_have_command = TOAST + "You have command"
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", PER_PLAYER, "1|@waitconn", "1|@waitloaded 1",
               "3|@hud", f"1|@narrative {CENTRAL_LINE}",
               # the guest takes its own central-layout shot before the Armory takes the host off the HUD
               shot("A", "layout-central-host", 2.5, shows=(COMMLINK, TAG)), "12|@armory 0",
               shot("A", "layout-armory-host", 3, hides=(TAG,)), "1|@hud", "1|@signal",
               "3|@coopbar open",
               shot("A", "control-host", 4, shows=(TAG + r".*Command: you", CHAT, ROWS + r"Ann \(you\)")),
               "1|@armory 0", shot("A", "armory-hidden", 3, hides=(ROWS, TAG)), "1|@hud",
               "1|@waitprompt", shot("A", "control-prompt", 1, shows=(DIALOG + r"Hand over command\?",)),
               "1|@batonanswer yes", "1|@waitnobaton",
               # the host's game plays Central's line again, and an open panel stays slid out while his portrait shows
               # (CoopPlayersPanel.ShowPlayers): in run rb2l8w2n it showed from before 87.5 s to 99.6 s, past this shot
               "1|@waitundrawn UINarrativeCommLink 60", "3|@coopbar open",
               shot("A", "control-take", 3, shows=(
                   TAG + r".*Command: Bob", drawn("CoopPanelAction", "CoopHUDScreen", "TAKE COMMAND"), CHAT)),
               # the guest's research stays open until this shot of the request is taken (the signal); closed 4 s after
               # the guest's own shot, it gave control back 0.3 s before this shot's step in run
               # 20261209-171034-test_guide_avenger_hud-muyzwz8g
               "6|@batonreq", "3|@coopbar open",
               shot("A", "control-deferred", 2, shows=(TAG + r".+ hands over command after closing their screen",),
                    hides=(drawn("CoopPanelAction", "CoopHUDScreen", "(?:TAKE|ASK FOR) COMMAND"),)), "1|@signal",
               "1|@waitbaton", shot("A", "control-back", 1.5, shows=(you_have_command,)),
               "1|@research AlienBiotech", "2|@sendfp", "1|@histinfo",
               "1|@waitsignal 120", film("A", "control-host", 12), "1|@waitprompt", "2|@batonanswer yes",
               "1|@waitnobaton", "1|@sendfp", "1|@histinfo", "3|@batonreq", "1|@waitbaton"] + SQUAD6 + [REPLACED]
            # the Geoscape's camera moves in before the mission is picked, as the guide's player sees it
            + ["1|@geoscape", "10|@screens"] + OPEN_MISSION
            + ["1|@sendfp", "1|@waitnobaton",
               shot("A", "squad-lend", 2, shows=(r"shot: shown UIProgressDialogue in the \w+ movie",)),
               "1|@waitbaton", "2|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"]] + GUEST + [
        "3|@hud", f"1|@narrative {CENTRAL_LINE}",
        shot("B", "layout-central-guest", 2.5, shows=(COMMLINK, TAG)), "1|@waitsignal 120",
        # the guest's HUD settles after the host's signal before the bar opens for its shot
        "8|@coopbar open",
        shot("B", "players-shown", 5, shows=(ROWS + r"Ann /", ROWS + r"Bob \(you\) ", TAG + r"Co-op \(2\)")),
        "1|@input KEY_C", shot("B", "players-hidden", 1, shows=(TAG,), hides=(ROWS,)),
        "1|@input KEY_C", shot("B", "players-back", 1, shows=(ROWS,)),
        # the host's shots of the players panel finish before the guest asks
        "8|@ask", "1|@waitbaton",
        shot("B", "control-arrives", 1.5, shows=(
            you_have_command, TAG + r".*Command: you", ROWS + r"Bob \(you\)")),
        "1|@open research", "1|@waitgrantreq",
        shot("B", "control-asked", 1, shows=(r"shot: screens .*UIChooseResearch",), hides=(TAG,)),
        "1|@waitsignal 120", "1|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@waitfeed 1", "3|@coopbar open",
        shot("B", "feed-live", 2.5, shows=(FEED + "Ann Started research on ", FOLLOW + "ANN", TAG)),
        "1|@pausemenu", "1|@geoticks",
        shot("B", "pause-hides", 1, shows=(r"shot: screens .*UIPauseMenu\(shown\)",),
             hides=(FOLLOW, ROWS, TAG)),
        "2|@geoticks", "1|@closescreen UIPauseMenu", "1|@geoticks", "1|@waitfp", "1|@histinfo",
        "1|@signal", film("B", "control-guest", 14), "3|@ask", "1|@waitbaton", "1|@waitfp", "1|@histinfo",
        "1|@waitnobaton", "1|@waitfp 600", "3|@coopbar open",
        shot("B", "squad-view", 2, shows=(
            drawn("CoopSquadHeader", "CoopHUDScreen", r"SQUAD / .+ is picking"),
            drawn(row, "CoopHUDScreen", r"\w+\. .+ \[Loadout\]"), drawn(row, "CoopHUDScreen", r"\w+\. .+ \| \S"),
            FOLLOW + ".+")),
        "1|@clickrow CoopSquadList button", "1|@waitbaton", "1|@ftab utility", "1|@fequip",
        # the host's take-back shots come while the guest's loadout stays open
        "8|@closescreen UIArmory_Loadout", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    ticks = re.findall(r"CoopHarness: geo ticks: (\d+) paused=(\w+)", result.logs.get("B", ""))
    paused = [int(n) for n, state in ticks if state == "true"]
    after = [int(n) for n, state in ticks if state == "false"]
    geo = ([] if len(paused) == 2 and paused[0] == paused[1] and len(after) == 1 and after[0] > paused[1]
           else [f"B: GeoTick counts in the pause menu and after it: {ticks}"])
    films, _ = film.films(result)
    rows = [problem for tag, label in (("A", "control-host"), ("B", "control-guest")) if label in films
            for problem in control_rows_problems(tag, films[label])]
    result.check({
        "A": ["player panel: hidden over UIArmory_MainMenu", "baton prompt: player 1 asks for control",
              "baton prompt answered: hand it over", "sound: Play_MenuOpenSmall", "toast shown: You have command",
              "sound: Play_MenuSelect", f"narrative {CENTRAL_LINE} queued=true",
              "squad select: dialog up: Bob is changing", "squad select: control back from player 1"],
        "B": ["input class: CoopHeadquartersInput", "co-op key:", "player panel: closed", "player panel: open",
              "toast shown: You have command", "sound: Play_MenuSelect",
              "player panel: hidden over UIChooseResearch", "player panel: hidden over UIPauseMenu",
              f"narrative {CENTRAL_LINE} queued=true"],
    }, also=shot.save(result) + shot.problems(result) + geo + film.save(result, list(CONTROL_GIFS)) + rows)


def test_guide_follow(play):
    # Follow mode (test_follow's steps). The host plays with the longest name Steam allows and starts research: the
    # guest's notices show the line, its co-op panel has a "FOLLOW <NAME>" row, and the guest clicks the row. The host opens the
    # research list over the Laboratory and selects a row; the guest shows the same list under the follow bar, which
    # shortens the name and holds Stop following and the guest's control button (the key H still opens the chat) while the tag and panel hide. The host
    # opens a soldier in the Armory and then customization, which follow mode does not mirror: the guest stays on the
    # soldier's Armory menu, and the bar says what the host does. The guest asks for control from the bar: after the
    # host's No it still follows; after the Yes following ends.
    shot = Shots()
    # Shots keeps the labels in the order the copy runs its shots
    button = shot("B", "follow-button", 2.5, shows=(FEED + ".+ Started research on ", FOLLOW))
    research = shot("B", "follow-research", 2, shows=(
        BAR + re.escape(f"Watching {SHORT_NAME}"), drawn("CoopFollowStop", "CoopHUDScreen", "Stop following"),
        drawn("CoopFollowTake", "CoopHUDScreen", "Ask for command"),
        drawn("CoopFollowBarFit", "CoopHUDScreen", "fits"), r"shot: screens .*UIChooseResearch"),
        hides=(TAG, CHAT, FOLLOW,
               r"shot: drawn (FacilityHeader|StaffSlots|UpgradeButton) on "))
    customize = shot("B", "follow-customize", 2, shows=(
        BAR + r"Watching .+ - Customizing a soldier", drawn("CoopFollowBarFit", "CoopHUDScreen", "fits"),
        r"shot: screens .*UIArmory_MainMenu"), hides=(rf"shot: screens .*{CUSTOMIZE}",))
    kept = shot("B", "follow-kept", 0.5, shows=(TOAST + ".+ [Kk]ept command", BAR + "Watching "))
    holder, follower = lockstep([
        ("fopen room Laboratory", "UIFacility_Labs"), ("fopen research", "UIChooseResearch"),
        ("fselect 1", "UIChooseResearch", [research]), ("closescreen UIChooseResearch", "UIFacility_Labs"),
        ("closescreen UIFacility_Labs", "base"),
        (f"fopen armory {SOLDIER}", "UIArmory_MainMenu"), ("fopen customize", "UIArmory_MainMenu", [customize]),
        (f"closescreen {CUSTOMIZE}", "UIArmory_MainMenu"), ("closescreen UIArmory_MainMenu", "base")])
    host = (BATON_RULES + ["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", PER_PLAYER, "1|@waitconn", "1|@waitloaded 1", f"1|@playername {LONG_NAME}",
               "1|@sendfp", "1|@waitfp", "1|@research AlienBiotech", "1|@waitfp"]
            + holder + ["1|@waitprompt", "1|@batonanswer no", "1|@waitprompt", "1|@batonanswer yes", "1|@waitfp",
                        "1|@histinfo"])
    guest = (BATON_RULES + [NAME_STEP["B"]] + GUEST
             + ["1|@hud", "1|@waitfp", "1|@sendfp", "1|@waitfeed 1", "3|@coopbar open", button,
                "1|@follow on", "1|@followframes", "1|@sendfp"]
             + follower + ["2|@followbar take", "1|@waittoast kept command", kept, "1|@followbar take",
                           "1|@waitbaton", "1|@sendfp", "1|@histinfo"])
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    result.check({
        "B": ["follow: started following player 0", "baton request: the holder said no",
              "follow: stopped: you have command"],
    }, also=shot.save(result) + shot.problems(result))
