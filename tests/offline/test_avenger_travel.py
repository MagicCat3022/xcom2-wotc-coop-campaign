"""Every map change the base game can start from a running Avenger has a verdict (skill://xcom2-modding 4.6).

A map load from a running Avenger can crash the game: a matinee sound's Wwise callback reads the world that LoadMap has
set to null (XCom2.exe+0x6d0695; 7 of 329 unpaused departures in the lab, none of 1,834 paused ones). The mod pauses
the world first (CoopDeparture.Hold) for its own departures and for the base game's exits it routes. The credits' Back
button (UICredits.OnCancel) crashed players this way until CoopCredits (P15), because no list of the base game's exits
existed.

travel_sites lists the base game's map-travel calls in the SDK's original sources: ConsoleCommand("disconnect"),
ConsoleCommand("open ..."), ConsoleCommand of a map command (m_strMapCommand), ClientTravel, the online event manager's
trips (ReturnToStartScreen, ReturnToMPMainMenu*), and the "exit" and "quit" commands that end the process. It leaves out
the classes whose name marks a layer that never runs on the Avenger (OTHER_LAYERS). VERDICTS gives each function that
holds such a call one verdict, for each of its calls:
- routed: an override (by) of the class, registered in ModClassOverrides, calls CoopDeparture.Hold in that function,
  or in the override's function that function hands its travel to (at);
- paused: a screen listener (by) pauses the world while that screen is open;
- exit: the process ends, no map loads;
- debug: only a cheat, console command or test automation reaches it;
- tactical: it runs only in a mission;
- unreached: no path from a running Avenger of a PC campaign reaches it (no caller, another platform, multiplayer);
- open: a player can reach it and nothing routes it yet; the reason says what is known.
The scan cannot prove a site reachable; it makes each one a decision, and it keeps each routed one wired.
"""
import re
from functools import cache
from pathlib import Path
from typing import NamedTuple

import pytest

from tests.offline import ucsource

SDK = ucsource.sdk_root()
pytestmark = pytest.mark.skipif(SDK is None, reason="needs the SDK's original sources (XCOM2_SDK)")

ENGINE_INI = ucsource.REPO / "WOTCCoopCampaign" / "Config" / "XComEngine.ini"
OVERRIDE = re.compile(r'^\+ModClassOverrides=\(BaseGameClass="(\w+)",\s*ModClass="(?:\w+\.)?(\w+)"\)', re.M)
# classes of the main menu, multiplayer, the challenge, ladder and skirmish modes (started from the main menu), a
# mission, and the test automation started from the command line
OTHER_LAYERS = re.compile(r"Shell|Multiplayer|MP(?=[A-Z_])|TLE_|ChallengeMode|Tactical|XGBattle|AutoTest|Benchmark")
# the online event managers declare the ReturnTo* trips (both end in DisconnectAll); ReturnToResistanceHQ and the
# other ReturnTo* names elsewhere move the Avenger on the Geoscape or a camera, not the map
TRIP_CLASSES = ("Engine/Classes/OnlineEventMgr.uc", "XComGame/Classes/XComOnlineEventMgr.uc")
KINDS = ("routed", "paused", "exit", "debug", "tactical", "unreached", "open")

INVITE = ("accepting an XCOM 2 invite in the Steam overlay during the campaign: CoopSteamJoin hands an invite that is "
          "not a co-op one, or that failed, to the game's own XComOnlineEventMgr.OnGameInviteAccepted")


class Verdict(NamedTuple):
    verdict: str    # one of KINDS
    reason: str
    by: str = ""    # routed: the override class; paused: the screen listener
    at: str = ""    # routed: the override's function that holds the departure, when it is not the site's function


VERDICTS = {
    # --- the mod's verdicts ---
    "UICredits.OnCancel": Verdict("routed", "the end-game credits' Back button (m_bGameOver; P15, bf22f1a)",
                                  "CoopCredits"),
    "UIPauseMenu.Disconnect": Verdict(
        "paused", "Exit to Main Menu: the listener pauses the world while the menu is open in a co-op campaign",
        "UIScreenListener_CoopPauseMenu"),
    "XGStrategy.LaunchTacticalBattle": Verdict(
        "routed", "the host's mission launch in a co-op campaign, from XComGameState_MissionSite.ConfirmMission: the "
        "Skyranger's arrival, Squad Select's launch of the Avenger defense or a Chosen's assault, the final mission, a "
        "Chosen's ambush. Its map command waits for the pause under the launch's loading movie (Q109; lab rate 1 of 965 "
        "unpaused host launches, run hlmj3gtg)", "CoopStrategy", "LeaveForMission"),
    # --- the process ends ---
    "UIPauseMenu.QuitGameDialogueCallback": Verdict("exit", "Quit to Desktop"),
    "UIPauseMenu.QuitGameMPRankedDialogueCallback": Verdict("exit", "Quit to Desktop from a ranked match"),
    "XComPlayerController.ALT_F4_QUIT": Verdict("exit", "Alt+F4"),
    # --- a mission only ---
    "UICombatLose.ExitGameDialogueCallback": Verdict("tactical", "the mission-lost screen (SeqAct_EndBattle)"),
    "UIReplay.Disconnect": Verdict("tactical", "the tactical replay viewer"),
    "XComPlayerController.TransferToNewMission": Verdict(
        "tactical", "a mission's transfer to its next map (X2Action_TransferToNewMission)"),
    "XComProfileGrid.Complete": Verdict("tactical", "a profiling actor only XComTacticalGame spawns"),
    # --- cheats, console commands, test automation ---
    "XComCheatManager.DoAutoTest": Verdict("debug", "exec cheat"),
    "XComCheatManager.ValidateHistory": Verdict("debug", "exec cheat"),
    "XComCheatManager.LoadLadderStart": Verdict("debug", "exec cheat"),
    "XComCheatManager.LoadChallengeStart": Verdict("debug", "exec cheat"),
    "XComCheatManager.LoadChallengeReplay": Verdict("debug", "exec cheat"),
    "XComCheatManager.MPLoadTacticalMap": Verdict("debug", "exec cheat"),
    "XComHQPresentationLayer.PreviewBuildCompleteCallback": Verdict(
        "debug", "the preview build's end: AlienAI_EndPreviewPlaythrough needs AlienHQ.bPreviewBuild, which only the "
        "ActivatePreviewBuild cheat sets (XComHeadquartersCheatManager)"),
    "Admin.ServerRestartMap": Verdict("debug", "the admin console command RestartMap"),
    "PlayerController.LocalTravel": Verdict("debug", "exec console command"),
    "GameInfo.ProcessClientTravel": Verdict(
        "debug", "the client step of WorldInfo.ServerTravel, which only console commands (Admin, SwitchLevel), "
        "GameInfo.RestartGame and a party's return start; XComGame never calls ServerTravel"),
    "GameInfo.RestartGame": Verdict("debug", "only AutoTestManager (test automation) calls it"),
    # --- no path from a running Avenger of a PC campaign ---
    "XComHQPresentationLayer.Disconnect": Verdict("unreached", "a private function nothing in its class calls"),
    "XComGameStateNetworkManager.OnNotifyConnectionClosed_NoDelegates": Verdict(
        "unreached", "the engine's fallback when a connection closes with no NotifyConnectionClosed delegate: a co-op "
        "session registers CoopJoin's and CoopMirrorKeeper's (CoopJoin.Init, from CoopLink when it hosts or joins) "
        "and never clears them"),
    "XComOnlineEventMgr.ConfirmCorruptProfileDestructionCallback": Verdict(
        "unreached", "Xbox 360 only (IsConsoleBuild(CONSOLE_Xbox360))"),
    "XComOnlineEventMgr.OnMPLoadTimeout": Verdict("unreached", "PS3 only (FINAL_RELEASE and CONSOLE_PS3)"),
    "XComPlayerController.OnDestroyedOnlineGame": Verdict(
        "unreached", "only the multiplayer lobby (UIMPShell_Lobby) registers it"),
    "GameInfo.SendPlayer": Verdict("unreached", "no caller in the SDK's script"),
    "GameInfo.ArbitrationRegistrationComplete": Verdict("unreached", "ranked multiplayer's arbitration"),
    "PlayerController.ClientArbitratedMatchEnded": Verdict("unreached", "ranked multiplayer's arbitration"),
    "PlayerController.PeerDesignatedAsClient": Verdict("unreached", "a peer-to-peer online session (multiplayer)"),
    "PlayerController.StartNetworkGame": Verdict(
        "unreached", "XComPlayerController replaces it (Pres.StartNetworkGame, the multiplayer shell)"),
    "PlayerController.RestartLevel": Verdict(
        "unreached", "XComPlayerController replaces it with its native exec RestartLevel"),
    "PlayerController.OnJoinTravelToSessionComplete": Verdict(
        "unreached", "the join step of ClientTravelToSession, which only GameInfo.TellClientsToTravelToSession "
        "sends (a multiplayer party)"),
    "PlayerController.ClientReturnToParty": Verdict("unreached", "a multiplayer party's return"),
    # --- a player can reach it; not routed ---
    "XComPresentationLayerBase.StartMPShellState": Verdict(
        "open", INVITE + ", which disconnects and opens the multiplayer menu"),
    "XComOnlineEventMgr.InviteFailed": Verdict(
        "open", INVITE + ": a failed invite goes back to the start screen"),
    "OnlineEventMgr.ShowSystemMessageOnMPMenus": Verdict(
        "open", INVITE + ": an invite with no settings, to a ranked match or of another version goes to the "
        "multiplayer menu"),
    "XComOnlineEventMgr.ReturnToMPMainMenuBase": Verdict(
        "open", "the end of ShowSystemMessageOnMPMenus' trip to the multiplayer menu (" + INVITE + ")"),
    "XComOnlineEventMgr.LoginChangeDelegate": Verdict(
        "open", "the platform's user signs out or changes during play: back to the start screen. Whether Steam on PC "
        "reports it during play is not known"),
    "XComOnlineEventMgr.LossOfSaveDeviceAccepted": Verdict(
        "open", "the save device is lost during play and the player picks Return to Start Screen; the dialog's pause "
        "ends before the trip (SetPause(false)). Whether Steam on PC reports a lost device is not known"),
    "XComPlayerControllerNativeBase.InitUniquePlayerId": Verdict(
        "open", "a sign-in (RequestLoginFeatures) while the controller has no PlayerReplicationInfo: back to the "
        "start screen. Not seen in the lab"),
}


class Site(NamedTuple):
    function: str   # Class.Function (a state's name for state code)
    kind: str       # disconnect, open, map command, exit, ClientTravel, or the ReturnTo* trip
    where: str


def trips(sdk: Path) -> frozenset[str]:
    names = set()
    for name in TRIP_CLASSES:
        c = ucsource.code(sdk / name)
        names |= {c.toks[i].text.lower() for i in c.headers if c.toks[i].text.startswith("ReturnTo")}
    return frozenset(names)


def console_command(c: ucsource.Code, i: int) -> str | None:
    """The travel a ConsoleCommand call at toks[i] starts, read from its argument."""
    level, j, arg = 0, i + 1, []
    while j < len(c.toks):
        level += {"(": 1, ")": -1}.get(c.toks[j].text, 0)
        if level == 0:
            break
        arg.append(c.toks[j])
        j += 1
    if any(t.text == "m_strMapCommand" for t in arg):
        return "map command"
    if len(arg) < 2 or arg[1].kind != "str":
        return None
    command = ucsource.unquote(arg[1].text).strip().lower()
    if command == "disconnect":    # "disconnect local" closes the connections and stays on the map
        return "disconnect"
    if command.split(" ")[0] == "open":
        return "open"
    return "exit" if command in ("exit", "quit") else None


@cache
def travel_sites(sdk: Path) -> tuple[Site, ...]:
    returns = trips(sdk)
    found = []
    for folder in ucsource.sdk_class_folders(sdk):
        for path in sorted(folder.glob("*.uc")):
            if OTHER_LAYERS.search(path.stem) or not re.search(rb"ConsoleCommand|ClientTravel|ReturnTo",
                                                               path.read_bytes()):
                continue
            c = ucsource.code(path)
            for i, t in enumerate(c.toks[:-1]):
                if t.kind != "word" or c.toks[i + 1].text != "(" or i in c.headers:
                    continue
                kind = (console_command(c, i) if t.text == "ConsoleCommand"
                        else "ClientTravel" if t.text == "ClientTravel"
                        else t.text if t.text.lower() in returns else None)
                span = c.span_at(i)
                if kind:
                    found.append(Site(f"{c.cls}.{span.name if span else '?'}", kind, t.where))
    return tuple(found)


def overrides() -> dict[str, str]:
    """BaseGameClass -> ModClass of the ModClassOverrides lines in the mod's XComEngine.ini (";" lines left out)."""
    return {base: mod for base, mod in OVERRIDE.findall(ENGINE_INI.read_text(encoding="utf-8"))}


def routed() -> list[tuple[str, str, Verdict]]:
    return [(*name.split("."), v) for name, v in VERDICTS.items() if v.verdict == "routed"]


def test_every_avenger_travel_site_has_a_verdict():
    # P15: UICredits.OnCancel left a running Avenger unpaused until CoopCredits, as no list of the base game's exits
    # existed. break: delete the UICredits.OnCancel row
    missing = [f"{s.where} {s.function}: {s.kind} has no verdict in VERDICTS" for s in travel_sites(SDK)
               if VERDICTS.get(s.function, Verdict("", "")).verdict not in KINDS]
    assert missing == []


def test_every_verdict_names_a_travel_site():
    # break: a row whose function holds no travel call (a misspelt name, which leaves the real site without a verdict)
    functions = {s.function for s in travel_sites(SDK)}
    assert sorted(set(VERDICTS) - functions) == []


def test_a_routed_site_has_its_override_registered():
    # an override class the engine never creates routes nothing. break: remove CoopCredits' ModClassOverrides line
    registered = overrides()
    assert [f"{cls}: {v.by} is not its ModClassOverrides class" for cls, _, v in routed()
            if registered.get(cls) != v.by] == []


def test_a_routed_site_holds_its_departure():
    # break: remove CoopCredits.OnCancel's or CoopStrategy.LeaveForMission's CoopDeparture.Hold call, or
    # CoopStrategy.LaunchTacticalBattle's call of LeaveForMission
    problems = []
    for cls, function, v in routed():
        c = ucsource.code(ucsource.MOD_CLASSES / f"{v.by}.uc")
        holder = v.at or function
        body = c.body(holder)
        if body is None or not any(body.start < i < body.end and c.qualifier(i) == "CoopDeparture"
                                   for i in c.calls("Hold")):
            problems.append(f"{v.by}.{holder} (for {cls}.{function}) does not call CoopDeparture.Hold")
        site = c.body(function)
        if v.at and (site is None or not any(site.start < i < site.end for i in c.calls(v.at))):
            problems.append(f"{v.by}.{function} does not hand its travel to {v.at}")
    assert problems == []


def test_a_paused_site_has_its_pause_listener():
    # break: drop the SetPause(true) call of UIScreenListener_CoopPauseMenu
    problems = []
    for name, v in VERDICTS.items():
        if v.verdict != "paused":
            continue
        cls = name.split(".")[0]
        path = ucsource.MOD_CLASSES / f"{v.by}.uc"
        c = ucsource.code(path) if path.exists() else None
        pauses = c is not None and any(c.toks[i + 2].text.lower() == "true" for i in c.calls("SetPause"))
        if c is None or not pauses or not any(t.text == cls for t in c.toks):
            problems.append(f"{name}: {v.by} does not pause the world for {cls}")
    assert problems == []
