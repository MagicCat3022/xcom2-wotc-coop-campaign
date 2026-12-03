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
from tests.test_follow import CUSTOMIZE, LONG_NAME, SHORT_NAME, SOLDIER, lockstep
from tests.test_join import EXTRA_MOD, NO_ANSWER, OPEN_ADDRESS_BOX
from tests.test_mission import GUEST_WINDOW_SHOWN, HOST_WINDOW_SHOWN, LAUNCH, NAME_STEP, OPEN_MISSION, SQUAD
from tests.test_strategy import BATON_RULES, GUEST, HOST
from tests.test_tactical import SQUAD6

pytestmark = pytest.mark.guide

# the new campaign's opening alerts, closed by class: a debug red screen can sit over one, and two can stack
# (test_avenger_autosave)
CLOSE_ALERTS = ["15|@screens", "1|@closescreen UIAlert", "2|@screens", "1|@closescreen UIAlert"]
# a campaign large enough that the guest's join screen shows the transfer's progress for a few seconds
HISTORY_KB = 4300
# what a player's PC shows: the game's shipped graphics settings and the main menu without the developer buttons
PLAYER_VIEW = dict(normal_graphics=True, player_menu=True)


@pytest.fixture(autouse=True)
def first_pair(monkeypatch):
    """The run leases the lab's first pair, whose host port is the game's default, 7778 (coopkit.lab.BASE_PORT): the
    shots show the port of the guide's examples, not the second pair's 7878."""
    monkeypatch.setenv("COOP_PAIR", "0")


def drawn(panel: str, screen: str, text: str) -> str:
    """The pattern of LogDrawn's line for a co-op text or button `panel` on `screen` that starts with `text` (each a
    regular expression)."""
    return rf"shot: drawn {panel} on {screen}: {text}"


ROWS = drawn("CoopHUDRows", "CoopHUDScreen", "")
CONTROL = drawn("CoopBatonLabel", "UIAvengerHUD", "")
CHAT = drawn("CoopChatButton", "UIAvengerHUD", "Chat")
PLAYERS = drawn("CoopPlayersButton", "UIAvengerHUD", "")
TOAST = drawn("CoopToastText", "CoopHUDScreen", "")
BANNER = drawn("CoopTurnBannerText", "CoopHUDScreen", "")
PRESENCE = drawn("CoopLineText", "CoopHUDScreen", "")
WAIT = drawn("CoopWaitText", "CoopHUDScreen", "")
LOADING = drawn("CoopLoadingTitle", "CoopLoadingScreen", "")
STOP = drawn("CoopLoadingStop", "CoopLoadingScreen", "")
COUNTER = drawn("CoopTurnCounter", "UISpecialMissionHUD", "")
FEED = drawn("EventNotice", "UIEventNotices", "")
FOLLOW = drawn("CoopFollowButton", "UIAvengerHUD", "Follow ")
BAR = drawn("CoopFollowBarText", "CoopHUDScreen", "")
DIALOG = drawn("DialogTitle", "UIDialogueBox", "")
# UI y of the screen's centre band: the camera centres the selected soldier on the screen's centre (540), and its flag
# floats up to UI y 320 in the guide's mission shots. A toast there hides that soldier's flag or the soldier.
CENTRE_BAND = (300, 780)
# UI x of the player list's left edge from the screen's centre (960 - CoopHUDScreen.PANEL_W - CoopBatonPanel.EdgeGap),
# and the UI y an Avenger toast stands at (CoopHUDScreen.TOAST_Y; a mission's toast stands higher, at 108)
LIST_LEFT = 295
AVENGER_TOAST_Y = 190


def toast_problems(where: str, text: str) -> list[str]:
    """Each toast box in `text` (LogDrawnControls' CoopToastBox lines) that reaches into CENTRE_BAND, or on the Avenger
    reaches over the player list's left edge."""
    found = []
    for top, bottom, right in re.findall(
            r"shot: drawn CoopToastBox on CoopHUDScreen: UI y (-?\d+) to (-?\d+), x -?\d+ to (-?\d+)", text):
        if int(top) < CENTRE_BAND[1] and int(bottom) > CENTRE_BAND[0]:
            found.append(f"{where}: the toast at UI y {top} to {bottom} reaches into the screen's centre band, UI y "
                         f"{CENTRE_BAND[0]} to {CENTRE_BAND[1]}")
        if int(top) == AVENGER_TOAST_Y and int(right) > LIST_LEFT:
            found.append(f"{where}: the toast ends at UI x {right} of the centre, over the player list from {LIST_LEFT}")
    return found


class Shots:
    """The label of each @shot step of a scenario, per copy, in the order the copy runs them (a second process's
    steps after its first process's), and what each shot must draw."""

    def __init__(self):
        self.labels: dict[str, list[str]] = {}
        self.want: list[tuple[str, str, tuple[str, ...], tuple[str, ...]]] = []

    def __call__(self, tag: str, label: str, delay: float = 1, shows: tuple[str, ...] = (),
                 hides: tuple[str, ...] = ()) -> str:
        """The @shot step; `shows` are patterns of lines its process logs after the shot, `hides` patterns of lines
        it does not log there."""
        self.labels.setdefault(tag, []).append(label)
        if shows or hides:
            self.want.append((tag, label, shows, hides))
        return f"{delay}|@shot"

    def save(self, result: RunResult) -> list[str]:
        """Writes each copy's shots, in the order it took them, as <outdir>\\guide\\<label>.png. Returns the copies
        whose shot count differs from their labels (a run that stopped early takes fewer)."""
        folder = result.outdir / "guide"
        folder.mkdir(exist_ok=True)
        problems = []
        for tag, labels in self.labels.items():
            files = [name for name in result.shots if name.startswith(f"{tag}-")]
            if len(files) != len(labels):
                problems.append(f"{tag}: {len(files)} screenshots for {len(labels)} @shot steps")
            for label, name in zip(labels, files):
                (folder / f"{label}.png").write_bytes(png((result.outdir / name).read_bytes()))
        return problems

    def problems(self, result: RunResult) -> list[str]:
        """Each shot's `shows` patterns it does not draw and its `hides` patterns it draws, from the lines its process
        logged after that @shot (CoopContentTests.LogDrawn) up to the next one, and each shot's toast in the screen's
        centre band (toast_problems). A restarted or rejoined copy's first process ("B1") logs before its second
        ("B")."""
        found = []
        blocks = {tag: (result.logs.get(f"{tag}1", "") + result.logs.get(tag, "")).split("CoopContent: shot taken")[1:]
                  for tag in self.labels}
        for tag, label, shows, hides in self.want:
            n = self.labels[tag].index(label)
            text = blocks[tag][n] if n < len(blocks[tag]) else ""
            found += [f"{tag} {label}: draws nothing like {p!r}" for p in shows if not re.search(p, text)]
            found += [f"{tag} {label}: draws {p!r}" for p in hides if re.search(p, text)]
        for tag, labels in self.labels.items():
            for label, text in zip(labels, blocks[tag]):
                found += toast_problems(f"{tag} {label}", text)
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
    # The host (Ann) starts a campaign and clicks Host co-op on the Avenger: the hosting dialog shows "Waiting for
    # players", the addresses guests join at, the copy button named for this PC's address and "Invite a Steam friend"
    # (never clicked: Steam's window shows the account's friends). The dialog shows the guide's example address
    # (@localaddress): the engine gives the lab PC's first address, which is WSL's. The copy button reads Copied, then
    # its label again (@hostcopied: a click would change the clipboard of the PC's user). Closed, the button reads Host
    # address.
    # The guest (Bob), on the main menu with one mod more than the host, clicks JOIN CO-OP in the menu: its recent
    # hosts (it joined the host before: @remember, as a run starts with no remembered hosts), then the address box. A
    # host name opens the warning with an example. An address nobody answers at shows the joining screen with its
    # no-answer hint after 20 s; with a give-up of 30 s the join then ends with the no-answer dialog. Then the guest
    # joins the host through the box, and the host refuses it for the extra mod: the guest's dialog lists the mod, and
    # the host's toast names the guest, whose name stays out of the host's player panel.
    shot = Shots()
    host_button = drawn("CoopHostButton", "UIAvengerHUD", "")
    host_screen = "CoopHostScreen"
    copy_button = drawn("CoopHostFirst", host_screen, "")
    result = play(Scenario({
        "A": [NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
        + ["2|@hud", shot("A", "host-button", 3, shows=(host_button + "Host co-op",)), "1|@port {port}",
           "1|@localaddress 192.168.1.20", "1|@clickui CoopHostButton", "2|@hostcopied",
           shot("A", "host-copied", 0.5, shows=(copy_button + "Copied",)),
           shot("A", "host-dialog", 3, shows=(
               drawn("CoopHostTitle", host_screen,
                     r"HOSTING CO-OP / Friends click JOIN CO-OP on the main menu and enter one of these addresses\."),
               drawn("CoopHostJoined", host_screen, "Waiting for players"),
               # the address ends its row, with no ", or your Wi-Fi"
               drawn(r"CoopHostRow\d", host_screen, r"Same network: 192\.168\.1\.20:7778\s*(?:\n|$)"),
               drawn(r"CoopHostRow\d", host_screen, "Tailscale: "), drawn(r"CoopHostRow\d", host_screen, "Internet: "),
               copy_button + "Copy same-network address",
               drawn("CoopHostTurns", host_screen, "Mission turns: each player"),
               drawn("CoopHostTurnsHelp", host_screen, "Each player: "),
               drawn("CoopHostSteam", host_screen, "Invite a Steam friend"),
               drawn("CoopHostClose", host_screen, "Close"))),
           "1|@closescreen CoopHostScreen",
           shot("A", "host-address", 2, shows=(host_button + "Host address",), hides=(r"shot: drawn CoopHost\w+ on CoopHostScreen",)),
           "1|@waitrefused", "1|@waittoast mods differ: join refused",
           # the refused guest is no player of the campaign: no row in the host's panel
           shot("A", "mods-refused", 0.5, shows=(TOAST + "Bob's mods differ: join refused", ROWS + r"HOST +Ann"),
                hides=(ROWS + ".*P2",)),
           "1|@waitguests 0", "1|@histinfo"],
        "B": [NAME_STEP["B"], "1|@remember 127.0.0.1 {port} 1 Ann", "30|@menurebuild",
              shot("B", "main-menu", 8, shows=(drawn("CoopJoinButton", "UIFinalShell", "JOIN CO-OP"),)),
              "1|@clickui CoopJoinButton",
              shot("B", "join-recent", 2, shows=(
                  drawn("CoopJoinTitle", "CoopJoinScreen",
                        r"JOIN CO-OP / Click a host you joined before, or enter an address\."),
                  drawn("CoopRecentHost0", "CoopJoinScreen", r"Ann - 127\.0\.0\.1:\d+ - last joined \d{4}-\d\d-\d\d"),
                  drawn("CoopJoinAddress", "CoopJoinScreen", "Enter an address"),
                  drawn("CoopJoinCancel", "CoopJoinScreen", "Cancel"))),
              "1|@clickui CoopJoinAddress",
              shot("B", "join-address", 2, shows=(drawn("InputTitle", "UIInputDialogue", r"Host address \(IP or IP:port\)"),)),
              "1|@inputaccept host.example.com",
              shot("B", "join-bad-address", 2, shows=(
                  DIALOG + "Host address", drawn("DialogText", "UIDialogueBox",
                                                 r"That is not an IP address\. Example: 192\.168\.1\.20:7778"))),
              "1|@dialogcancel", "1|@joinretryseconds 30", f"3|@inputaccept {NO_ANSWER}",
              shot("B", "join-noanswer", 24, shows=(
                  LOADING + "JOINING A CO-OP CAMPAIGN",
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", rf"\W*Connecting to {re.escape(NO_ANSWER)}"),
                  drawn("CoopLoadingNoAnswer", "CoopLoadingScreen",
                        r"No answer yet\. Check the address, the port forward, or Tailscale\."),
                  STOP + "Cancel")),
              "1|@waitdialog no answer from the host",
              shot("B", "join-gaveup", 1, shows=(DIALOG + "Co-op: no answer from the host",), hides=(LOADING,)),
              "1|@dialogcancel", "1|@joinretryseconds 300"] + OPEN_ADDRESS_BOX
        + ["2|@inputaccept 127.0.0.1:{port}", "1|@waitrefused",
           shot("B", "mods-differ", 2, shows=(
               drawn("CoopModsTitle", "CoopModsScreen", "MODS DO NOT MATCH / Your game and the host's game need the same mods"),
               drawn("CoopModsBody", "CoopModsScreen", r"Install or turn off the listed mods, then restart the game and join again\."),
               drawn("CoopModsYouHaveLabel", "CoopModsScreen", "You have, the host lacks:"),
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
    # shot of its loading screen (it may reach the host's mission for a moment first), so its soldiers wait the launch
    # wait.
    # Round 1: the launch wait's box shows under the host's YOUR TURN. A test toast shows above the banner while YOUR
    # TURN and the box show (toast-spot), and again once the host's soldier panel and ability bar are up (toast-hud; it
    # waits for its toast, as the host can show "Bob dropped" first when the guest reached the mission): the toast's
    # spot in a mission, checked by eye (clear of the selected soldier's flag, the ability bar and the shot HUD) and by
    # each shot's toast box (toast_problems). The host presses Start without them and plays the guest's soldiers; then
    # the guest starts again and joins the running mission as a watcher.
    # Round 2: the host moves and pings while the guest watches; the guest holds its hand-over ack 6 s, so the host
    # shows "Handing the turn to". The host watches the guest's turn: the banner names the guest, and the presence box
    # under it shows the guest's selected soldier, then the guest selects the soldier it reloads with, and the box names
    # that soldier with its Reload. In its turn the guest's HUD shows Chat (H); the guest presses Tab with the mouse on
    # a host soldier (no toast) and clicks it (the toast names the host), and sends a chat line with its key (H).
    # Round 3: the host wins the mission; the guest sees the host return to the Avenger.
    # Back on the Avenger the guest closes its mission summary, then its copy goes out of sync (@breaksync, as in
    # test_resync): the host's next batch shows it, and the host sends its campaign again. The summary the guest closed
    # does not come back with that reload (its log holds "debrief: summary up" once). The host's Avenger shows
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
               f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1"] + SQUAD
            # the guest's research, twice: kept, then handed over; the host takes control back
            + ["1|@waitprompt", shot("A", "baton-prompt", 2, shows=(DIALOG + r"Hand over control\?",)),
               "6|@batonanswer no", "1|@waitprompt", "6|@batonanswer yes", "6|@batonreq", "1|@waitbaton",
               # chat and soldier owners, once the toast "You have control" (4 s) has gone
               "5|@clickui CoopChatButton",
               shot("A", "chat-input", 2, shows=(HOST_WINDOW_SHOWN,), hides=(TOAST,)),
               "1|@chatsend Squad is ready - launching soon", "3|@armory 0",
               shot("A", "armory-owner", 3, shows=(drawn("CoopOwnerButton", "UIArmory_MainMenu", "Owner: HOST Ann"),)), "1|@hud",
               # the guest's scan; then the Geoscape, where the host opens the mission
               "1|@waitprompt", "12|@batonanswer yes", "10|@batonreq", "1|@waitbaton", "1|@geoscape", "10|@screens"]
            + OPEN_MISSION
            + [shot("A", "squad-select", 2, shows=(
                   drawn("CoopAssignSlot", "UISquadSelect", "Slot 1"),
                   drawn("CoopAssignOwner", "UISquadSelect", "Player: HOST Ann"),
                   drawn("CoopAssignLine", "UISquadSelect", r"1 Ann .*2 Ann .*3 Bob .*4 Bob"))),
               "1|@sendfp", "1|@waitprompt", "1|@batonanswer yes", "3|@screens",
               "2|@tagsquad", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0",
               "1|@waittactical", "1|@missionstart",
               # round 1: the host's turn with the launch wait's box, then the guest's soldiers
               "1|@waitbanner YOUR TURN", "0.1|@toast Toast spot check",
               shot("A", "toast-spot", 1, shows=(TOAST + "Toast spot check", BANNER + "YOUR TURN",
                                                 COUNTER + r"YOUR TURN / Bob watches / \d+",
                                                 WAIT + "Waiting for Bob to load the mission")),
               "1|@waitmyturn", "0.1|@toast Toast spot check", "0.1|@waittoast Toast spot check",
               shot("A", "toast-hud", 0.5, shows=(TOAST + "Toast spot check", COUNTER + r"YOUR TURN / Bob watches / \d+",
                                                 WAIT + "Waiting for Bob to load the mission"),
                    hides=(BANNER,)),
               shot("A", "launch-wait", 5, shows=(
                   WAIT + r"Waiting for Bob to load the mission\. You take over in \d+:\d\d\.",
                   drawn("CoopStartWithoutButton", "CoopHUDScreen", "Start without them")), hides=(BANNER, TOAST)),
               "1|@clickui CoopStartWithoutButton", "1|@waittoast until they are back",
               shot("A", "launch-started", 0.5, shows=(TOAST + "You play Bob's soldiers until they are back",),
                    hides=(WAIT,)),
               "2|@endturn", "1|@waitmyturn", "2|@endturn",
               # round 2: the host's own soldiers, once the guest watches; then the guest's turn. The ping waits for
               # the toast that the guest is back to go
               "1|@waitmyturn", "1|@waitjoins 2", "1|@waitloaded 2", "1|@waittoast is back",
               "5|@move owner:0 4", "1|CoopPing", shot("A", "ping", 1, hides=(TOAST,)), "3|@move owner:0 4", "2|@endturn",
               "1|@waitline Handing the turn to", shot("A", "handing", 0.5, shows=(WAIT + "Handing the turn to Bob",)),
               "1|@waitbanner selected",
               shot("A", "watch", 0.5, shows=(COUNTER + r"BOB'S TURN / You watch / \d+", PRESENCE + r"Bob has .+ selected"),
                    hides=(BANNER,)),
               "1|@waitbanner Reload", shot("A", "watch-feed", 0.3, shows=(
                   PRESENCE + r"Bob (?:has|is planning a move with) (.+?)(?: selected)? / Bob: \1 - Reload",)),
               "1|@waitmyturn", "1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1",
               "2|@dismiss", "20|@syncfp", "3|GiveResource Supplies 10", "1|@waittoast the campaign again",
               shot("A", "resync-host", 0.3, shows=(TOAST + r"Your game sends .+ the campaign again",),
                    hides=(drawn("AvengerCap", "UIAvengerHUD", ""),)),
               "1|@waitresync 1", "1|@sendfp", "1|@histinfo"])
    guest = ([NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waitline Receiving the host's campaign",
              shot("B", "join-receiving", 1, shows=(
                  LOADING + "JOINING A CO-OP CAMPAIGN",
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", r"DONE  Connecting to .+"),
                  drawn(r"CoopLoadingStep\d", "CoopLoadingScreen", r">  Receiving the campaign \(."),
                  STOP + "Cancel")),
              "1|@waitstrategy", "7|@open research", "3|@waittoast kept control",
              shot("B", "baton-kept", 0.5, shows=(TOAST + ".*kept control",)),
              "3|@open research", "1|@waitbaton", shot("B", "baton-mine", 3, shows=(CONTROL + "Control: you",)),
              "1|@waitgrantreq",
              shot("B", "baton-requested", 1, shows=(CONTROL + ".+ takes control when you close this screen",)),
              "2|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@hud",
              shot("B", "chat-received", 7), "2|@barracks",
              shot("B", "barracks", 3, shows=(drawn("CoopOwnerTag", "UIPersonnel_Armory", "HOST Ann"),
                                              drawn("CoopOwnerTag", "UIPersonnel_Armory", "P2 Bob"))), "1|@hud",
              "1|@pausemenu",
              shot("B", "save-greyed", 2, shows=tuple(drawn("DisabledItem", "UIPauseMenu", item)
                                                      for item in ("Save Game", "Load Game", "Change Difficulty"))),
              "1|@closescreen UIPauseMenu",
              # the guest stops its scan as a player does (the scan key again), before game days pass on its clock
              "1|@geoscape", "10|@scankey", shot("B", "geo-asking", 1), "1|@waitbaton", "2.5|@scankey",
              "1|@waitnobaton", "2|@hud",
              "1|@waitfp 600", "1|@ask", "1|@waitmapchange",
              shot("B", "launch-loading", 8, shows=(LOADING + "THE HOST IS LAUNCHING A MISSION",))])
    rejoin = ([NAME_STEP["B"], "1|@holdack 6", "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmyturn",
               shot("B", "turn-guest", 0.5, shows=(BANNER + "YOUR TURN", COUNTER + r"YOUR TURN / Ann watches / \d+",
                                                  drawn("CoopMissionChat", "UITacticalHUD", r"Chat \(H\)"))),
               "1|@cyclesoldier owner:0", "1|@clicksoldier owner:0",
               shot("B", "soldier-click", 0.5, shows=(TOAST + "Ann moves this soldier on their turn",)),
               "2|@move owner:1 4", "1|@presskey H",
               f"1|@chatsend {chat}", shot("B", "chat-mission", 0.5, shows=(GUEST_WINDOW_SHOWN,)),
               "2|@clicksoldier owner:1", "1|@useability owner:1 Reload owner:1", "5|@endturn", "1|@passturns",
               shot("B", "return-loading", 6, shows=(LOADING + "THE HOST IS RETURNING TO THE AVENGER",)),
               "1|@waitstrategy", "1|@waitscreen CoopDebriefScreen 300", "5|@clickui CoopDebriefClose",
               "1|@waitlinegone reviewing the mission", "1|@waitsynced", "1|@breaksync",
               "1|@waittoast Out of sync with the host",
               shot("B", "resync-guest", 0.3, shows=(TOAST + "Out of sync with the host: loading its campaign",)),
               "1|@waitfp", "1|@histinfo"])
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin},
                           start_after={"B": ("A", "the host pressed Start without them after")},
                           desync=("B",), timeout=2400, **PLAYER_VIEW))
    result.check({
        "A": ["baton prompt answered: keep it", "baton prompt answered: hand it over", "Start without them pressed",
              "player 1: the host pressed Start without them after",
              "status line: Handing the turn to", f"chat Player 2: {chat}", "ping from player 0 (Ping: Ann)"],
        "B1": ["pause menu: save disabled on co-op client", "pause menu: load and difficulty disabled on co-op client"],
        "B": ["turn banner: YOUR TURN (player 1)", "ping from player 0 (Ping: Ann)", "presskey H runs: CoopChat",
              "mission loading: begin (back to the Avenger)", "debrief: closed by the player", "resync done: in sync"],
    }, match={"B": [r"useability Reload source=\d+ .*submitted=true"]},
        also=shot.save(result) + shot.problems(result)
        + ([] if result.logs.get("B", "").count("debrief: summary up") == 1
           else ["B: the summary came up again after the player closed it and the resync reloaded the Avenger"]))


def test_guide_drops(play):
    # The guest's (Bob's) game dies in its own turn and starts again: the host (Ann) waits for it in one box with Take
    # over now, presses the button while the guest loads the mission, and plays its soldiers in round 1. The host
    # conceals its squad at its round-2 YOUR TURN. The "Bob is back" toast (4 s) covers the SQUAD CONCEALED label, which
    # the HUD draws for a few seconds from the concealment, so the host conceals after the toast has gone. Then the host
    # saves and quits: the guest sees the host leave, with Stop waiting. The host starts again, opens the Load screen
    # (the co-op tag), loads the newest save and hosts again by itself; the guest rejoins and plays its turn.
    shot = Shots()
    take_over = drawn("CoopTakeOverButton", "CoopHUDScreen", "Take over now")
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waittoast dropped",
        shot("A", "drop-wait", 0.5, shows=(
            TOAST + r"Bob dropped(?!\.)",
            WAIT + r"Waiting for Bob to reconnect\. You take over in \d+:\d\d\.", take_over)),
        "1|@waitline is loading the mission",
        shot("A", "drop-loading", 0.5, shows=(WAIT + r"Bob is loading the mission\. You take over in \d+:\d\d\.", take_over)),
        "0.5|@clickui CoopTakeOverButton", "1|@waittoast until",
        shot("A", "drop-takeover", 0.5, shows=(TOAST + "You play Bob's soldiers until they are back",)),
        "1|@waitmyturn", "2|@endturn", "1|@waitbanner YOUR TURN", "4.5|@conceal",
        shot("A", "turn-host", 1, hides=(TOAST,)),
        "1|@waitmyturn", "1|@waitloaded 3", "2|@save", "1|@quit"]
    guest = [NAME_STEP["B"]] + GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@move owner:1 4", "6|@groups"]
    rejoin = [NAME_STEP["B"], "1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmapchange",
              "1|@waitline The host left",
              shot("B", "host-left", 4, shows=(LOADING + "THE HOST LEFT", STOP + "Stop waiting")),
              "1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"]
    restart = [NAME_STEP["A"], "1|@port {port}", "2|@loadscreen", shot("A", "load-screen", 5), "1|@loadscreenpick {saved}",
               "1|@waittactical", "1|@waitmyturn", "1|@waitloaded 1", "2|@endturn", "1|@waitmyturn", "2|@endturn",
               "1|@sendfp", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin}, restart={"A": restart},
                           timeout=1800, **PLAYER_VIEW))
    result.check({
        "A1": ["Take over now pressed", "conceal: squad concealed before="],
        "A": ["loadscreen pick entry=", "host: co-op campaign loaded on a mission: hosting again"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)"],
    }, match={"A": [r"load screen: tagged save_[^:\r\n]+: [^\r\n]*\| CO-OP "]},
        also=shot.save(result) + shot.problems(result))


def test_guide_cutscene(play):
    # Ann hosts, Bob joins, and Ann wins the first mission. Back on the Avenger, the first mission's story movie waits
    # for Bob to reconnect; while it plays, Bob's box names it: on the Avenger, or on the loading screen while his game
    # still loads the Avenger. The run keeps its cutscenes.
    shot = Shots()
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", "2|EndBattle true", "1|@waitpostmission", "1|@waitloaded 3", "2|@dismiss",
        "1|@sendfp", "1|@histinfo"]
    guest = [NAME_STEP["B"]] + GUEST + [
        "1|@waittactical", "1|@waitline is watching a cutscene", "1|@clickui CoopDebriefClose",
        shot("B", "cutscene-wait", 3, shows=(drawn("Coop(?:WaitText|LoadingNoAnswer)", "Coop(?:HUD|Loading)Screen",
                                                   r"Ann is watching a cutscene\."),
                                             # the player list names the movie too, not the loot screen under it
                                             ROWS + ".*Watching a cutscene"),
             # the guest's summary of the mission is closed
             hides=(ROWS + ".*Looking at the inventory", drawn("CoopDebriefTitle", "CoopDebriefScreen", ""))),
        "1|@waitstrategy", "1|@waitfp 600", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=1500, cutscenes=True, **PLAYER_VIEW))
    result.check(also=shot.save(result) + shot.problems(result))


def test_guide_avenger_hud(play):
    # The co-op HUD on the Avenger; Ann hosts, Bob joins. The guest hides the player panel with its Players button and
    # shows it again; the host's panel hides over the Armory. The guest asks for control: the prompt opens on the host,
    # which hands control over, and the guest's toast says it has control. The guest opens research; the host takes
    # control, which waits for the guest's research screen to close. Each Control box holds the Chat button. The host
    # starts research: the guest's notices show the line, and its co-op bar has a Follow button. The guest's pause menu
    # pauses its world: the bar, the Follow button and the player panel hide at once, and the HUD's GeoTick waits until
    # the menu closes.
    shot = Shots()
    you_have_control = TOAST + "You have control"
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1",
               shot("A", "control-host", 4, shows=(CONTROL + "Control: you", CHAT, ROWS + r"HOST +Ann \(you\) .*has control")),
               "1|@armory 0", shot("A", "armory-hidden", 3, hides=(ROWS, PLAYERS)), "1|@hud",
               "1|@waitprompt", shot("A", "control-prompt", 1, shows=(DIALOG + r"Hand over control\?",)),
               "1|@batonanswer yes", "1|@waitnobaton",
               shot("A", "control-take", 3, shows=(
                   CONTROL + "Control: Bob", drawn("CoopBatonAsk", "UIAvengerHUD", "Take control"), CHAT)),
               "6|@batonreq",
               shot("A", "control-deferred", 2, shows=(CONTROL + ".+ hands over control after closing their screen",),
                    hides=(r"shot: drawn CoopBatonAsk ",)),
               "1|@waitbaton", shot("A", "control-back", 1.5, shows=(you_have_control,)),
               "1|@research AlienBiotech", "2|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"]] + GUEST + [
        shot("B", "players-shown", 5, shows=(ROWS + r"HOST +Ann .* / P2 +Bob \(you\) ", PLAYERS + r"Players \(2\)")),
        "1|@clickui CoopPlayersButton", shot("B", "players-hidden", 1, shows=(PLAYERS,), hides=(ROWS,)),
        "1|@clickui CoopPlayersButton", shot("B", "players-back", 1, shows=(ROWS,)),
        "8|@ask", "1|@waitbaton",
        shot("B", "control-arrives", 1.5, shows=(
            you_have_control, CONTROL + "Control: you", ROWS + r".* / P2 +Bob \(you\) +connected +has control")),
        "1|@open research", "1|@waitgrantreq",
        shot("B", "control-asked", 1, shows=(CONTROL + ".+ takes control when you close this screen",)),
        "4|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@waitfeed 1",
        shot("B", "feed-live", 2.5, shows=(FEED + "Ann started research on ", FOLLOW + "Ann", CONTROL)),
        "1|@pausemenu", "1|@geoticks",
        shot("B", "pause-hides", 1, shows=(r"shot: screens .*UIPauseMenu\(shown\)",),
             hides=(FOLLOW, ROWS, PLAYERS, CONTROL, r"shot: drawn CoopChatButton ", r"shot: drawn CoopBatonAsk ")),
        "2|@geoticks", "1|@closescreen UIPauseMenu", "1|@geoticks", "1|@waitfp", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    ticks = re.findall(r"CoopHarness: geo ticks: (\d+) paused=(\w+)", result.logs.get("B", ""))
    paused = [int(n) for n, state in ticks if state == "true"]
    after = [int(n) for n, state in ticks if state == "false"]
    geo = ([] if len(paused) == 2 and paused[0] == paused[1] and len(after) == 1 and after[0] > paused[1]
           else [f"B: GeoTick counts in the pause menu and after it: {ticks}"])
    ini = result.games["B"] / "Config" / "XComCoopHUD.ini"
    saved = ini.read_text(encoding="utf-8", errors="replace") if ini.exists() else "(no file)"
    result.check({
        "A": ["player panel: hidden over UIArmory_MainMenu", "baton prompt: player 1 asks for control",
              "sound: Play_MenuOpenSmall", "toast shown: You have control", "sound: Play_MenuSelect"],
        "B": ["Players button pressed: panel hidden", "player panel: hidden by its button",
              "Players button pressed: panel shown", "toast shown: You have control", "sound: Play_MenuSelect",
              "player panel: hidden over UIChooseResearch", "player panel: hidden over UIPauseMenu"],
    }, also=shot.save(result) + shot.problems(result) + geo
        + ([] if "bPlayersHidden=False" in saved else [f"B's XComCoopHUD.ini: {saved!r}"]))


def test_guide_squad_lend(play):
    # A guest changes its own soldier's loadout in the squad the host picks (test_squad_lend's steps); Ann hosts, Bob
    # joins. The squad has six soldiers, three each (Squad Size II): the guest's squad panel lists the squad, with a
    # loadout button for each of the guest's three, and the co-op bar's Follow button shows. A click on the first
    # button opens that soldier's loadout, and the host's Squad Select waits under the lend dialog with Take control
    # back. The guest equips another utility item and closes the loadout: control goes back to the host.
    shot = Shots()
    loadout_button = drawn(r"CoopSquadLoadout\d", "CoopHUDScreen", "")
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1"] + SQUAD6
            + ["1|@geoscape", "10|@screens"] + OPEN_MISSION
            + ["1|@sendfp", "1|@waitnobaton",
               shot("A", "squad-lend", 2, shows=(r"shot: shown UIProgressDialogue in the \w+ movie",)),
               "1|@waitbaton", "2|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"]] + GUEST + [
        "1|@waitfp 600",
        shot("B", "squad-view", 2, shows=(
            drawn("CoopSquadText", "CoopHUDScreen", r"\S"), drawn("CoopSquadBoxFit", "CoopHUDScreen", "fits"),
            FOLLOW + ".+",
            loadout_button + "Change .+'s loadout"),
            hides=(drawn(r"CoopSquadLoadout[123]", "CoopHUDScreen", ""),)),
        "1|@clickui CoopSquadLoadout4", "1|@waitbaton", "1|@ftab utility", "1|@fequip",
        "8|@closescreen UIArmory_Loadout", "1|@waitnobaton", "1|@waitfp 300", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    result.check({"A": ["squad select: dialog up: Bob is changing", "squad select: control back from player 1"]},
                 also=shot.save(result) + shot.problems(result))


def test_guide_follow(play):
    # Follow mode (test_follow's steps). The host plays with the longest name Steam allows and starts research: the
    # guest's notices show the line, its co-op bar has a "Follow <name>" button, and the guest clicks the button. The host opens the
    # research list over the Laboratory and selects a row; the guest shows the same list under the follow bar, which
    # shortens the name and holds the guest's control button and Chat while the Control box hides its own. The host
    # opens a soldier in the Armory and then customization, which follow mode does not mirror: the guest stays on the
    # soldier's Armory menu, and the bar says what the host does. The guest asks for control from the bar: after the
    # host's No it still follows; after the Yes following ends.
    shot = Shots()
    # Shots keeps the labels in the order the copy runs its shots
    button = shot("B", "follow-button", 2.5, shows=(FEED + ".+ started research on ", FOLLOW))
    research = shot("B", "follow-research", 2, shows=(
        BAR + re.escape(f"Watching {SHORT_NAME}"), drawn("CoopFollowStop", "CoopHUDScreen", "Stop following"),
        drawn("CoopFollowTake", "CoopHUDScreen", "Ask for control"), drawn("CoopFollowChat", "CoopHUDScreen", "Chat"),
        drawn("CoopFollowBarFit", "CoopHUDScreen", "fits"), r"shot: screens .*UIChooseResearch"),
        hides=(r"shot: drawn (CoopBatonAsk|CoopChatButton) on ",
               r"shot: drawn (FacilityHeader|StaffSlots|UpgradeButton) on "))
    customize = shot("B", "follow-customize", 2, shows=(
        BAR + r"Watching .+ - Customizing a soldier", drawn("CoopFollowBarFit", "CoopHUDScreen", "fits"),
        r"shot: screens .*UIArmory_MainMenu"), hides=(rf"shot: screens .*{CUSTOMIZE}",))
    kept = shot("B", "follow-kept", 0.5, shows=(TOAST + ".+ kept control", BAR + "Watching "))
    holder, follower = lockstep([
        ("fopen room Laboratory", "UIFacility_Labs"), ("fopen research", "UIChooseResearch"),
        ("fselect 1", "UIChooseResearch", [research]), ("closescreen UIChooseResearch", "UIFacility_Labs"),
        ("closescreen UIFacility_Labs", "base"),
        (f"fopen armory {SOLDIER}", "UIArmory_MainMenu"), ("fopen customize", "UIArmory_MainMenu", [customize]),
        (f"closescreen {CUSTOMIZE}", "UIArmory_MainMenu"), ("closescreen UIArmory_MainMenu", "base")])
    host = (BATON_RULES + ["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1", f"1|@playername {LONG_NAME}",
               "1|@sendfp", "1|@waitfp", "1|@research AlienBiotech", "1|@waitfp"]
            + holder + ["1|@waitprompt", "1|@batonanswer no", "1|@waitprompt", "1|@batonanswer yes", "1|@waitfp",
                        "1|@histinfo"])
    guest = (BATON_RULES + [NAME_STEP["B"]] + GUEST
             + ["1|@hud", "1|@waitfp", "1|@sendfp", "1|@waitfeed 1", button,
                "1|@follow on", "1|@followframes", "1|@sendfp"]
             + follower + ["2|@followbar take", "1|@waittoast kept control", kept, "1|@followbar take",
                           "1|@waitbaton", "1|@sendfp", "1|@histinfo"])
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    result.check({
        "B": ["follow: started following player 0", "baton request: the holder said no",
              "follow: stopped: you have control"],
    }, also=shot.save(result) + shot.problems(result))


# a line of Central's that the game plays over the Avenger with his portrait (UINarrativeCommLink, top right)
CENTRAL_LINE = "X2NarrativeMoments.Strategy.Central_Support_No_Supply_Income"
COMMLINK = r"shot: shown UINarrativeCommLink in the 2D movie"


def test_guide_layout(play):
    # The co-op controls at the top right next to the game's own UI: the Avenger while Central talks (his portrait
    # under the resource bar), on the host and on the guest, and the host's Armory soldier screen (the soldier header).
    # COOP_NORMAL_SIZE=1920x1080 takes the same shots at 1080p.
    shot = Shots()
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1", "3|@hud", f"1|@narrative {CENTRAL_LINE}",
               shot("A", "layout-central-host", 2.5, shows=(COMMLINK, CONTROL)), "12|@armory 0",
               shot("A", "layout-armory-host", 3, shows=(CONTROL,)), "1|@hud", "1|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"]] + GUEST + ["3|@hud", f"1|@narrative {CENTRAL_LINE}",
                                        shot("B", "layout-central-guest", 2.5, shows=(COMMLINK, CONTROL)), "1|@waitfp",
                                        "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    result.check({"A": [f"narrative {CENTRAL_LINE} queued=true"], "B": [f"narrative {CENTRAL_LINE} queued=true"]},
                 also=shot.save(result) + shot.problems(result))
