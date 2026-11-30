"""The screenshots of the player's guide (docs/guide/index.html): two copies on the game's shipped graphics settings
(Scenario.normal_graphics) play through the co-op screens a player meets, and each "@shot" has a label. A run
writes each labelled shot as <run folder>\\guide\\<label>.png; the guide's images are picked from there.

    uv run pytest -m guide -n 0
"""
import re
import struct
import zlib

import pytest

from coopkit.runner import RunResult, Scenario
from tests.test_join import EXTRA_MOD
from tests.test_mission import LAUNCH, OPEN_MISSION, SQUAD
from tests.test_strategy import GUEST, HOST

pytestmark = pytest.mark.guide

# the new campaign's opening alerts, closed by class: a debug red screen can sit over one, and two can stack
# (test_avenger_autosave)
CLOSE_ALERTS = ["15|@screens", "1|@closescreen UIAlert", "2|@screens", "1|@closescreen UIAlert"]
# a campaign large enough that the guest's join screen shows the transfer's progress for a few seconds
HISTORY_KB = 4300


class Shots:
    """The label of each @shot step of a scenario, per copy, in the order the copy runs them (a second process's
    steps after its first process's)."""

    def __init__(self):
        self.labels: dict[str, list[str]] = {}

    def __call__(self, tag: str, label: str, delay: float = 1) -> str:
        self.labels.setdefault(tag, []).append(label)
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

    def problems(self, result: RunResult, tag: str, label: str, shows: tuple[str, ...] = (),
                 hides: tuple[str, ...] = ()) -> list[str]:
        """The `shows` patterns the shot `label` of copy `tag` does not draw and the `hides` patterns it draws, from
        the lines its process logged after that @shot (CoopContentTests.LogDrawn) up to the next one."""
        blocks = result.logs.get(tag, "").split("CoopContent: shot taken")[1:]
        n = self.labels[tag].index(label)
        text = blocks[n] if n < len(blocks) else ""
        return ([f"{tag} {label}: draws nothing like {p!r}" for p in shows if not re.search(p, text)]
                + [f"{tag} {label}: draws {p!r}" for p in hides if re.search(p, text)])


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
    # The host starts a campaign and clicks Host co-op on the Avenger: the hosting dialog shows the addresses guests
    # join at and "Invite a Steam friend", on while nobody has joined.
    # The guest, on the main menu with one mod more than the host, opens Join co-op (its recent hosts, then the
    # address box), joins through the box, and the host refuses it for the extra mod. The guest closes the refusal
    # dialog; the main menu shows only after its first seconds, so its shot comes last.
    shot = Shots()
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
        + ["2|@hud", shot("A", "host-button", 3), "1|@port {port}", "1|@clickui CoopHostButton",
           shot("A", "host-dialog", 3), "1|@closescreen CoopHostScreen", "1|@waitrefused", "1|@waitguests 0",
           "1|@histinfo"],
        "B": ["30|@clickui CoopJoinButton", shot("B", "join-recent", 2),
              "1|@clickui CoopJoinAddress", shot("B", "join-address", 2), "1|@inputaccept 127.0.0.1:{port}",
              "1|@waitrefused", shot("B", "mods-differ", 2), "1|@dialogcancel", shot("B", "main-menu", 5),
              "1|@netinfo"],
    }, extra_mods={"B": [EXTRA_MOD]}, apart=("B",), normal_graphics=True, timeout=900))
    result.check({
        "A": ["host dialog: address", "host dialog: Steam button Switch", "join refused, partner's mods differ"],
        "B": ["clickui CoopJoinButton", "the host refused the join: mods differ:"],
    }, match={"B": [r"shot: drawn DialogTitle on UIDialogueBox: Co-op: mods do not match"]}, also=shot.save(result))


def test_guide_campaign(play):
    # One campaign from the join to the return to the Avenger after a mission.
    # Avenger: the guest joins a 4 MB campaign (the join screen's progress). It opens research without control: the
    # host keeps control, then hands it over on the second request; the host takes it back while the guest's research
    # is open. The host chats and opens a soldier's Armory screen, the guest the soldier list and the pause menu (its
    # Save item greyed). The guest starts a scan on the Geoscape without control: the scan asks, runs once the host
    # hands control over, and the guest stops it.
    # Launch: the host opens the mission and lines up the squad in Squad Select, which the guest watches; the guest
    # asks for control there, so the host launches only after the guest's shot. The guest's game dies during the
    # launch, after the shot of its loading screen (it may reach the host's mission for a moment first), so its
    # soldiers wait the launch wait (2:00), then the host plays them in round 1. Once the wait is over, the guest
    # starts again and joins the running mission as a watcher.
    # Round 2: the host moves and pings while the guest watches; the guest holds its hand-over ack 6 s, so the host
    # shows "Handing the turn to"; the guest moves while the host watches.
    # Round 3: the host wins the mission; the guest sees the host return to the Avenger.
    # Back on the Avenger the guest's copy goes out of sync (@breaksync, as in test_resync): the host's next batch
    # shows it, and the host sends its campaign again.
    shot = Shots()
    # MeetAllFactions: the Avenger's starting site, the Resistance HQ, can be scanned once its faction has met XCOM
    # (XComGameState_Haven.CanBeScanned). Its new-soldier alerts and their intro movies are clicked away before the
    # host hosts.
    host = (["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|MeetAllFactions 1", "2|@alerts all 180", "1|@hud", "1|@screens",
               f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", "1|@waitconn", shot("A", "joined", 2),
               "1|@waitloaded 1"] + SQUAD
            # the guest's research, twice: kept, then handed over; the host takes control back
            + ["1|@waitprompt", shot("A", "baton-prompt", 2), "6|@batonanswer no",
               "1|@waitprompt", "6|@batonanswer yes", shot("A", "partner-control", 4), "2|@batonreq", "1|@waitbaton",
               # chat and soldier owners
               "2|@clickui CoopChatButton", shot("A", "chat-input", 2), "1|@inputaccept Squad is ready - launching soon",
               shot("A", "chat-line", 1), "2|@armory 0", shot("A", "armory-owner", 3), "1|@hud",
               # the guest's scan; then the Geoscape, where the host opens the mission
               "1|@waitprompt", "12|@batonanswer yes", "10|@batonreq", "1|@waitbaton", "1|@geoscape", "10|@screens"]
            + OPEN_MISSION
            + [shot("A", "squad-select", 2), "1|@sendfp", "1|@waitprompt", "1|@batonanswer yes", "3|@screens",
               "2|@tagsquad", "2|@squadlaunch", "1|@waitscreen UISkyrangerArrives 240", "2|@clickui Button0",
               "1|@waittactical", "1|@missionstart", "1|@waitmyturn", shot("A", "turn-host", 0.5), "2|@endturn",
               "1|@waitline to load the mission", shot("A", "launch-wait", 1), "1|@waittoast did not load",
               shot("A", "launch-timeout", 0.5),
               # round 1: the guest's soldiers; round 2: the host's own, once the guest watches
               "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitjoins 2", "1|@waitloaded 2",
               "3|@move owner:0 4", "1|CoopPing", shot("A", "ping", 1), "3|@move owner:0 4", "2|@endturn",
               "1|@waitline Handing the turn to", shot("A", "handing", 0.5)]
            + [shot("A", f"watch-guest-{n}", 2.5) for n in range(1, 7)]
            + ["1|@waitmyturn", "1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1",
               "2|@dismiss", "1|@syncfp", "20|GiveResource Supplies 10", "1|@waittoast the campaign again",
               shot("A", "resync-host", 0.3), "1|@waitresync 1", "1|@sendfp", "1|@histinfo"])
    guest = (["1|@connect 127.0.0.1 {port}", "1|@waitline Receiving the host's game", shot("B", "join-receiving", 1),
              "1|@waitstrategy", shot("B", "avenger-guest", 5),
              "2|@open research", shot("B", "baton-asking", 2), "1|@waittoast kept control", shot("B", "baton-kept", 0.5),
              "3|@open research", "1|@waitbaton", shot("B", "baton-mine", 3), "1|@waitgrantreq",
              shot("B", "baton-requested", 1), "2|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@hud",
              shot("B", "chat-received", 7), "2|@barracks", shot("B", "barracks", 3), "1|@hud",
              "1|@pausemenu", shot("B", "save-greyed", 2), "1|@closescreen UIPauseMenu",
              # the guest stops its scan as a player does (the scan key again), before game days pass on its clock
              "1|@geoscape", "10|@scankey", shot("B", "geo-asking", 1), "1|@waitbaton", shot("B", "geo-scanning", 1.5),
              "1|@scankey", "1|@waitnobaton", "2|@hud",
              "1|@waitfp 600", shot("B", "squad-view", 1), "1|@ask", "1|@waitmapchange", shot("B", "launch-loading", 8)])
    rejoin = (["1|@holdack 6", "1|@connect 127.0.0.1 {port}", shot("B", "rejoin-loading", 10), "1|@waittactical"]
              + [shot("B", f"watch-host-{n}", 2.5) for n in range(1, 7)]
              + ["1|@waitmyturn", shot("B", "turn-guest", 0.5), "2|@move owner:1 4", "3|@move owner:1 4",
                 "3|@endturn", "1|@passturns", shot("B", "return-loading", 6), "1|@waitstrategy", "1|@waitsynced",
                 "1|@breaksync", "1|@waittoast Out of sync with the host", shot("B", "resync-guest", 0.3), "1|@waitfp",
                 "1|@histinfo"])
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin},
                           start_after={"B": ("A", "player 1 did not load the mission in 2:00")},
                           desync=("B",), normal_graphics=True, timeout=2400))
    result.check({
        "A": ["baton prompt answered: keep it", "baton prompt answered: hand it over",
              "player 1 did not load the mission in 2:00: the host plays its soldiers", "status line: Handing the turn to"],
        "B1": ["pause menu: save disabled on co-op client"],
        "B": ["turn banner: YOUR TURN (player 1)", "mission loading: begin (back to the Avenger)", "resync done: in sync"],
    }, also=shot.save(result))


def test_guide_drops(play):
    # The guest's game dies in its own turn and starts again: the host waits for it, presses Take over now while it
    # loads the mission, and plays its soldiers in round 1. In round 2 the host saves and quits: the guest sees the
    # host leave. The host starts again, opens the Load screen (the co-op tag), loads the newest save and hosts
    # again by itself; the guest rejoins and plays its turn.
    shot = Shots()
    host = HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@waittoast dropped. Their turn starts again",
        shot("A", "drop-wait", 0.5), "1|@waitline is loading the mission", shot("A", "drop-loading", 0.5),
        "0.5|@clickui CoopTakeOverButton", "1|@waittoast until", shot("A", "drop-takeover", 0.5),
        "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitloaded 3", "2|@save", "1|@quit"]
    guest = GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@move owner:1 4", "6|@groups"]
    rejoin = ["1|@connect 127.0.0.1 {port}", "1|@waittactical", "1|@waitmapchange", "1|@waitline The host left",
              shot("B", "host-left", 4), shot("B", "host-left-later", 15), "1|@waittactical", "1|@waitmyturn",
              "2|@endturn", "1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"]
    restart = ["1|@port {port}", "2|@loadscreen", shot("A", "load-screen", 5), "1|@loadscreenpick", "1|@waittactical",
               "1|@waitmyturn", "1|@waitloaded 1", "2|@endturn", "1|@waitmyturn", "2|@endturn", "1|@sendfp",
               "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": rejoin}, restart={"A": restart},
                           normal_graphics=True, timeout=1800))
    result.check({
        "A1": ["Take over now pressed"],
        "A": ["loadscreen pick entry=0", "host: co-op campaign loaded on a mission: hosting again"],
        "B": ["guest: lost the host", "mission loading: begin (the host left)"],
    }, also=shot.save(result))


def test_guide_avenger_hud(play):
    # The co-op HUD on the Avenger. The guest hides the player panel with its Players button and shows it again; the
    # host's panel hides over the Armory. The guest asks for control: the prompt opens on the host, which hands
    # control over, and the guest's toast says it has control. The guest opens research; the host takes control,
    # which waits for the guest's research screen to close. Each Control box holds the Chat button. The host starts
    # research: the guest's feed shows the line under its Follow button. The guest's pause menu pauses its world: the
    # feed, the Follow button and the player panel hide at once, and the HUD's GeoTick waits until the menu closes.
    shot = Shots()
    rows = r"shot: drawn CoopHUDRows on CoopHUDScreen: "
    label = r"shot: drawn CoopBatonLabel on UIAvengerHUD: "
    host = (["2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1", shot("A", "control-host", 4),
               "1|@armory 0", shot("A", "armory-hidden", 3), "1|@hud",
               "1|@waitprompt", shot("A", "control-prompt", 1), "1|@batonanswer yes", "1|@waitnobaton",
               shot("A", "control-take", 3), "6|@batonreq", shot("A", "control-deferred", 2), "1|@waitbaton",
               shot("A", "control-back", 1.5), "1|@research AlienBiotech", "2|@sendfp", "1|@histinfo"])
    guest = GUEST + [shot("B", "players-shown", 5), "1|@clickui CoopPlayersButton", shot("B", "players-hidden", 1),
                     "1|@clickui CoopPlayersButton", shot("B", "players-back", 1),
                     "8|@ask", "1|@waitbaton", shot("B", "control-arrives", 1.5),
                     "1|@open research", "1|@waitgrantreq", shot("B", "control-asked", 1),
                     "4|@closescreen UIChooseResearch", "1|@waitnobaton", "1|@waitfeed 1", shot("B", "feed-live", 1),
                     "1|@pausemenu", "1|@geoticks", shot("B", "pause-hides", 1), "2|@geoticks",
                     "1|@closescreen UIPauseMenu", "1|@geoticks", "1|@waitfp", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, normal_graphics=True, timeout=900))
    shown = shot.problems(result, "B", "players-shown", shows=(rows + r"HOST .* / PLAYER 2 ",
                                                               r"shot: drawn CoopPlayersButton on CoopHUDScreen: Players \(2\)"))
    hidden = shot.problems(result, "B", "players-hidden", shows=(r"shot: drawn CoopPlayersButton ",), hides=(rows,))
    back = shot.problems(result, "B", "players-back", shows=(rows,))
    armory = shot.problems(result, "A", "armory-hidden", hides=(rows, r"shot: drawn CoopPlayersButton "))
    host_box = shot.problems(result, "A", "control-host", shows=(
        label + "Control: you", r"shot: drawn CoopChatButton on UIAvengerHUD: Chat", rows + r"HOST .*has control"))
    take = shot.problems(result, "A", "control-take", shows=(
        label + "Control: ", r"shot: drawn CoopBatonAsk on UIAvengerHUD: Take control",
        r"shot: drawn CoopChatButton on UIAvengerHUD: Chat"))
    arrives = shot.problems(result, "B", "control-arrives", shows=(
        r"shot: drawn CoopToastText on CoopHUDScreen: You have control", label + "Control: you",
        rows + r".* / PLAYER 2 .*\(you\) +connected +has control"))
    deferred = shot.problems(result, "A", "control-deferred", shows=(
        label + r".+ hands over control after closing their screen",), hides=(r"shot: drawn CoopBatonAsk ",))
    asked = shot.problems(result, "B", "control-asked", shows=(label + r".+ takes control when you close this screen",))
    back_host = shot.problems(result, "A", "control-back", shows=(
        r"shot: drawn CoopToastText on CoopHUDScreen: You have control",))
    feed = r"shot: drawn CoopFeedText\d on CoopHUDScreen: "
    follow = r"shot: drawn CoopFollowButton on CoopHUDScreen: Follow "
    feed_live = shot.problems(result, "B", "feed-live", shows=(feed + r".+ started research on ", follow, label))
    pause = shot.problems(result, "B", "pause-hides", shows=(r"shot: screens .*UIPauseMenu\(shown\)",),
                          hides=(feed, follow, rows, r"shot: drawn CoopPlayersButton ", label,
                                 r"shot: drawn CoopChatButton ", r"shot: drawn CoopBatonAsk "))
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
    }, also=shot.save(result) + shown + hidden + back + armory + host_box + take + arrives + deferred + asked
        + back_host + feed_live + pause + geo
        + ([] if "bPlayersHidden=False" in saved else [f"B's XComCoopHUD.ini: {saved!r}"]))
