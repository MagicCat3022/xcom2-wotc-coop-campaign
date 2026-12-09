//---------------------------------------------------------------------------------------
//  FILE:    CoopSteamJoin.uc
//  PURPOSE: Joining by Steam invite (bSteamInvites, XComCoopCampaign.ini).
//           Host ("Invite a Steam friend" on the hosting dialog, CoopMenu.SteamFromAvenger): an online session
//             marked as co-op (squad cost and turn time set to marker values, as Team Dragonpunk did), its Steam
//             lobby and Steam game server, then a server over Steam sockets (URL option "steamsockets", as
//             XComShellPresentationLayer does for non-LAN games) and Steam's invite window. The game's lobby holds
//             2 members, so one friend joins this way; a group of 3 or 4 hosts by address (the co-op screen's "Host co-op").
//             The session lasts until this game opens the main menu (UIShell.InitScreen destroys it): missions and
//             loads keep its game server, so guests reconnect to the same Steam id. Hosting again while this game's
//             session is up reuses it; any other session is destroyed first.
//           Guest: the game's own invite handler (XComOnlineEventMgr.OnGameInviteAccepted) sends the player to the
//             multiplayer lobby, so ours replaces it (Init: at the game's start, and on the main menu and the
//             Avenger, in case the game's handler registered later): a co-op invite ends any old session, joins the
//             invite's session, resolves the host's address and connects over Steam sockets; any other invite goes
//             on to the game's handler. Away from the main menu, in a co-op campaign or with a connection, a co-op
//             invite is refused before anything changes, with a dialog (RefuseInvite).
//           Drops: over Steam sockets a killed game closes nothing. The host noticed a killed guest 48 s, 52 s and
//             63 s after the kill with a small campaign (runs 20261130-092714-steamprobe_invite on the code before
//             the poll, 20261130-091519-steamprobe_invite and 20261130-112332-steamprobe_button with it), and only at
//             the engine's time-out (180 s in that run) after a 4.8 MB one (run 20261130-011508-steamprobe_invite). Steam closes the P2P
//             session about 24 s after a game dies. Each guest sends the host its Steam id ("CoopSteamId"), the
//             host polls that guest's P2P session (HostTick), and a closed one starts a roll call (CoopRole). A
//             guest that does not answer is gone, and the host closes its engine connection as the engine would
//             (HostGuestGone). On one Steam account both games have the same Steam id and the poll never saw the
//             session close, so the poll needs two accounts to test.
//           Lab-tested on one Steam account in two games (run 20261130-112332-steamprobe_button): the button path,
//           the join by invite, a mission and the return after the 98 s movie, a load on the Avenger (the guest
//           stays connected), and hosting again over Steam after a load from the main menu. Untested, needs two
//           accounts: the host's lobby step ("All players have joined", "Kicking off game"), the invite click in
//           Steam, the P2P poll, and two PCs.
//           A plain Object (delegates on online interfaces must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopSteamJoin extends Object config(CoopCampaign);

const COOP_MARKER_SQUAD_COST = 7777777;
const COOP_MARKER_TURN_TIME = 7777;
const SESSION_NAME = 'Game';
const POLL_SECONDS = 2;    // host: seconds between two polls of the guests' P2P sessions

var config bool bSteamInvites;
var config int SteamPort;
var config float ServerDelay;   // host: seconds from the session to the server over Steam sockets

// runtime state (config only so the default may be written)
var config bool bInited;
var config bool bOwnSession;               // this game created the co-op session it holds
var config bool bStarting;                 // host: a session is starting; its server opens next (OpenServer)
var config array<string> GuestSteamIds;    // host, by slot: the guest's Steam id ("CoopSteamId"; "" = none)
var config array<string> GuestLoginNames;  // host, by slot: the name the guest's connection logged in with
var config array<int> SessionUp;           // host, by slot: 1 while the guest's P2P session is up
var config int PolledAt;                   // host: clock seconds of the last poll

var bool bOverlay;                         // open the invite window once the server is open
var OnlineGameSearchResult PendingInvite;  // guest: the co-op invite this game joins (JoinCoopInvite), once its old session is gone

static function OnlineSubsystem OSS()
{
	return class'GameEngine'.static.GetOnlineSubsystem();
}

// Steam runs, with the game's Steam lobby interface.
static function bool SteamReady()
{
	return OSS() != none && OnlineGameInterfaceXCom(OSS().GameInterface) != none;
}

static function Init()
{
	local CoopSteamJoin Join;

	if (!default.bSteamInvites || !SteamReady() || `ONLINEEVENTMGR == none)
	{
		return;
	}
	OSS().GameInterface.ClearGameInviteAcceptedDelegate(0, `ONLINEEVENTMGR.OnGameInviteAccepted);
	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Join = new class'CoopSteamJoin';
	OSS().GameInterface.AddGameInviteAcceptedDelegate(0, Join.OnGameInviteAccepted);
	`log("Steam invites handled by co-op",, 'CoopSteam');
}

// The game suppresses the lobby, game server and P2P lines; a report from a Steam session needs them. A Steam host
// adds about 0.7 MB an hour (the game server's settings every 60 s), against the mod's own 4.5 MB an hour.
static function ShowSteamLogs()
{
	class'WorldInfo'.static.GetWorldInfo().ConsoleCommand("unsuppress DevOnline", false);
	class'WorldInfo'.static.GetWorldInfo().ConsoleCommand("unsuppress DevNet", false);
}

//---------------------------------------------------------------------------------------
// Host

// bAuto: hosting again after a load (CoopLink.HostLoadedGame); the invite window opens only for a new session,
// since guests of a session that is still up reconnect by themselves.
static function bool HostSteam(bool bAuto)
{
	local CoopSteamJoin Join;

	if (!SteamReady())
	{
		`log("host: no Steam online subsystem",, 'CoopSteam');
		return false;
	}
	Init();
	ShowSteamLogs();
	Join = new class'CoopSteamJoin';
	Join.bOverlay = true;
	if (OSS().GameInterface.GetGameSettings(SESSION_NAME) != none)
	{
		if (default.bOwnSession)
		{
			`log("host: the co-op session is still up: opening its server again",, 'CoopSteam');
			Join.bOverlay = !bAuto;
			Join.OpenServer();
			return true;
		}
		`log("host: ending an old online session first",, 'CoopSteam');
		default.bStarting = true;
		OSS().GameInterface.AddDestroyOnlineGameCompleteDelegate(Join.OnOldSessionGoneForHost);
		if (OSS().GameInterface.DestroyOnlineGame(SESSION_NAME))
		{
			return true;
		}
		default.bStarting = false;
		OSS().GameInterface.ClearDestroyOnlineGameCompleteDelegate(Join.OnOldSessionGoneForHost);
		`log("host: DestroyOnlineGame failed to start",, 'CoopSteam');
		return false;
	}
	return Join.CreateSession();
}

function OnOldSessionGoneForHost(name SessionName, bool bWasSuccessful)
{
	OSS().GameInterface.ClearDestroyOnlineGameCompleteDelegate(OnOldSessionGoneForHost);
	`log("host: old session" @ SessionName @ "ended=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful),, 'CoopSteam');
	CreateSession();
}

function bool CreateSession()
{
	local XComOnlineGameSettings Settings;

	default.bOwnSession = false;
	default.bStarting = true;
	// XComOnlineGameSettings is abstract ("Can't create object"); the game's own custom matches use this class. A
	// private match as the game makes one: private slots only, advertised to Steam (its lobby and game server).
	Settings = new class'XComOnlineGameSettingsDeathmatchUnranked';
	Settings.NumPublicConnections = 0;
	// 2, as the game's private match: the game's lobby holds 2 members, and its host sets the game server on the
	// lobby (which completes the guest's JoinOnlineGame) only when the member count equals a connection count
	// ("OnSteamLobbyChatUpdated: All players have joined", then "Kicking off game").
	Settings.NumPrivateConnections = 2;
	Settings.SetNetworkType(eMPNetworkType_Private);
	Settings.bAllowInvites = true;
	Settings.bUsesPresence = true;
	Settings.bAllowJoinViaPresence = true;
	Settings.bAllowJoinInProgress = true;
	Settings.bIsLanMatch = false;
	Settings.SetMaxSquadCost(COOP_MARKER_SQUAD_COST);
	Settings.SetTurnTimeSeconds(COOP_MARKER_TURN_TIME);
	OSS().GameInterface.AddCreateOnlineGameCompleteDelegate(OnCreateOnlineGameComplete);
	if (!OSS().GameInterface.CreateOnlineGame(0, SESSION_NAME, Settings))
	{
		OSS().GameInterface.ClearCreateOnlineGameCompleteDelegate(OnCreateOnlineGameComplete);
		default.bStarting = false;
		`log("host: CreateOnlineGame failed to start",, 'CoopSteam');
		return false;
	}
	return true;
}

function OnCreateOnlineGameComplete(name SessionName, bool bWasSuccessful)
{
	OSS().GameInterface.ClearCreateOnlineGameCompleteDelegate(OnCreateOnlineGameComplete);
	`log("host: session" @ SessionName @ "created=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful),, 'CoopSteam');
	if (!bWasSuccessful)
	{
		default.bStarting = false;
		return;
	}
	default.bOwnSession = true;
	// The session reports done before its Steam lobby and Steam game server exist; they follow within about 1.5 s.
	// The game's own private matches open their server 1 s after the session, too (OSSOnCreateUnrankedGameComplete).
	// The timer sits on the player controller: WorldInfo is static and refuses timers.
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().SetTimer(default.ServerDelay, false, nameof(OpenServer), self);
}

function OpenServer()
{
	local string Error;

	default.bStarting = false;
	// through CoopLink, so the server is reopened over Steam sockets after a mission is built
	if (!class'CoopLink'.static.HostOpen(default.SteamPort, true))
	{
		Error = "CreateServer failed";
	}
	`log("host: server over Steam sockets port=" $ default.SteamPort @ "error=" $ Error,, 'CoopSteam');
	LogState("after hosting");
	if (Error == "" && bOverlay)
	{
		ShowInvite();
	}
}

// Steam's invite window ("Choose Friend to Invite"). It needs the Steam overlay.
static function ShowInvite()
{
	local bool bShown;

	bShown = OSS().PlayerInterfaceEx != none && OSS().PlayerInterfaceEx.ShowInviteUI(0, "XCOM 2 co-op campaign");
	`log("host: invite overlay opened=" $ class'CoopHarness'.static.BoolStr(bShown),, 'CoopSteam');
	if (!bShown)
	{
		class'CoopRoster'.static.Toast("Steam invite failed: turn on the Steam overlay and try again");
	}
}

// The host closes its Steam server to host by address (CoopLink.HostClose): the session's lobby would still take
// an invite to a server that is gone.
static function EndSession()
{
	if (!default.bOwnSession || !SteamReady() || OSS().GameInterface.GetGameSettings(SESSION_NAME) == none)
	{
		return;
	}
	default.bOwnSession = false;
	`log("host: ending the co-op session ended=" $ class'CoopHarness'.static.BoolStr(OSS().GameInterface.DestroyOnlineGame(SESSION_NAME)),, 'CoopSteam');
}

// The session as the online subsystem holds it: this player's Steam id, the lobby an invite points at, the Steam
// game server id guests connect to ("steam.<id>"), and the net manager's connections.
static function LogState(string Why)
{
	local OnlineSubsystemSteamworks Steam;
	local OnlineGameInterfaceXCom LobbyGame;
	local OnlineGameSettings Settings;
	local UniqueNetId Id;
	local string UserId, LobbyId, ServerId, Resolved;

	Steam = OnlineSubsystemSteamworks(OSS());
	LobbyGame = OnlineGameInterfaceXCom(OSS().GameInterface);
	if (Steam != none)
	{
		OSS().PlayerInterface.GetUniquePlayerId(0, Id);
		UserId = Steam.UniqueNetIdToInt64(Id);
		if (LobbyGame != none)
		{
			Id = LobbyGame.CurrentLobbyId;
			LobbyId = Steam.UniqueNetIdToInt64(Id);
			Id = LobbyGame.CurrentGameServerId;
			ServerId = Steam.UniqueNetIdToInt64(Id);
		}
	}
	Settings = OSS().GameInterface.GetGameSettings(SESSION_NAME);
	OSS().GameInterface.GetResolvedConnectString(SESSION_NAME, Resolved);
	`log("state" @ Why $ ": interface=" $ OSS().GameInterface.Class.Name @ "user=" $ UserId
		@ "session=" $ (Settings != none ? string(int(Settings.GameState)) : "none") @ "lobby=" $ LobbyId @ "server=" $ ServerId
		@ "resolved=" $ Resolved @ "listening=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection())
		@ "client=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasClientConnection()),, 'CoopSteam');
}

// Host: "CoopSteamId"(slot, Steam id, login name) from a guest that joined over Steam sockets.
static function HostOnSteamId(array<byte> RawParams)
{
	local OnlineGameInterfaceXCom LobbyGame;
	local UniqueNetId Id;
	local string IdText, LoginName;
	local int Slot;

	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	IdText = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	LoginName = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	LobbyGame = OnlineGameInterfaceXCom(OSS().GameInterface);
	if (class'CoopRole'.static.IsGuest() || Slot <= 0 || Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS
		|| LobbyGame == none || !class'OnlineSubsystem'.static.StringToUniqueNetId(IdText, Id))
	{
		return;
	}
	if (default.GuestSteamIds.Length < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS)
	{
		default.GuestSteamIds.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
		default.GuestLoginNames.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
		default.SessionUp.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	}
	default.GuestSteamIds[Slot] = IdText;
	default.GuestLoginNames[Slot] = LoginName;
	default.SessionUp[Slot] = 1;
	`log("host: player" @ Slot @ "is Steam user" @ IdText @ "(" $ LoginName $ "): P2P session server="
		$ class'CoopHarness'.static.BoolStr(LobbyGame.GetP2PSessionState(Id)) @ "client="
		$ class'CoopHarness'.static.BoolStr(LobbyGame.GetP2PSessionState(Id, true)),, 'CoopSteam');
}

// CoopLink.Tick, host with a server over Steam sockets: a guest whose P2P session closed starts a roll call.
static function HostTick()
{
	local OnlineGameInterfaceXCom LobbyGame;
	local UniqueNetId Id;
	local int Slot, Now;
	local bool bUp;

	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (!class'CoopLink'.default.bHostSteam || !`XCOMNETMANAGER.HasServerConnection()
		|| (Now - default.PolledAt < POLL_SECONDS && Now >= default.PolledAt))
	{
		return;
	}
	default.PolledAt = Now;
	LobbyGame = OnlineGameInterfaceXCom(OSS().GameInterface);
	if (LobbyGame == none)
	{
		return;
	}
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (Slot >= default.GuestSteamIds.Length || default.GuestSteamIds[Slot] == ""
			|| !class'OnlineSubsystem'.static.StringToUniqueNetId(default.GuestSteamIds[Slot], Id))
		{
			continue;
		}
		bUp = LobbyGame.GetP2PSessionState(Id);
		if (bUp == (default.SessionUp[Slot] != 0))
		{
			continue;
		}
		if (bUp)
		{
			default.SessionUp[Slot] = 1;
			`log("host: player" @ Slot $ "'s Steam session is up again",, 'CoopSteam');
			continue;
		}
		default.SessionUp[Slot] = 0;
		class'CoopRole'.static.RollCall();
		`log("host: player" @ Slot $ "'s Steam session closed: roll call" @ class'CoopRole'.default.RollToken,, 'CoopSteam');
	}
}

// CoopRole.RollCallDone, host: guest Slot did not answer the roll call. A guest killed over Steam sockets keeps its
// engine connection until InitialConnectTimeout, and while that connection is in the network manager's list the
// host holds its histories and merges for it (CoopJoin.AllConnectionsApproved, CoopRoster.HoldMerges). When the
// guest's P2P session is closed, the host closes that connection (CoopRole.CloseConnection). Commands carry no
// connection, so the entry is the one with the guest's login name.
static function HostGuestGone(int Slot)
{
	local XComGameStateNetworkManager NetMgr;
	local string LoginName;
	local int Idx, i, Other;

	if (!class'CoopLink'.default.bHostSteam || Slot >= default.SessionUp.Length || default.SessionUp[Slot] != 0
		|| default.GuestLoginNames[Slot] == "")
	{
		return;
	}
	LoginName = default.GuestLoginNames[Slot];
	default.GuestSteamIds[Slot] = "";
	NetMgr = `XCOMNETMANAGER;
	Idx = INDEX_NONE;
	foreach class'CoopRole'.default.ConnectedSlots(Other)
	{
		if (class'CoopRoster'.static.DisplayName(Other) == LoginName)
		{
			`log("host: player" @ Other @ "has the same name as gone player" @ Slot $ ": the engine closes the connection after its time-out",, 'CoopSteam');
			return;
		}
	}
	for (i = 0; i < NetMgr.Connections.Length; i++)
	{
		if (NetMgr.Connections[i].ConnectedPlayerName == LoginName)
		{
			if (Idx != INDEX_NONE)
			{
				`log("host: two connections named" @ LoginName $ ": the engine closes them after their time-out",, 'CoopSteam');
				return;
			}
			Idx = i;
		}
	}
	if (Idx == INDEX_NONE)
	{
		return;
	}
	`log("host: player" @ Slot $ "'s Steam session is closed: closing its connection" @ Idx,, 'CoopSteam');
	class'CoopRole'.static.CloseConnection(Idx);
}

//---------------------------------------------------------------------------------------
// Guest

static function bool IsCoopInvite(const out OnlineGameSearchResult InviteResult)
{
	local XComOnlineGameSettings Settings;

	Settings = XComOnlineGameSettings(InviteResult.GameSettings);
	return Settings != none && Settings.GetMaxSquadCost() == COOP_MARKER_SQUAD_COST && Settings.GetTurnTimeSeconds() == COOP_MARKER_TURN_TIME;
}

// A co-op invite from Inviter (its host's name, "" = none) accepted away from the main menu while this game plays a co-op
// campaign, holds a connection (a guest's to its host, a host's server) or reconnects to its host. A join to another
// host starts from the main menu (CoopLink.GuestConnect), so the invite is refused before it touches anything: this
// game's Steam session, its reconnect and its connection stay, and a dialog tells the player (CoopLink.Tick). Before
// 2026-12-08 the invite first stopped the reconnect, ended this game's Steam session and joined the invite's lobby, and
// only then did the join make no attempt (GuestConnect) or, earlier, fail with "WinSock: binding to port 0 failed
// (10022)" and leave the guest's reconnect aimed at the new host.
static function bool RefuseInvite(string Inviter)
{
	local WorldInfo WI;
	local string Held;

	WI = class'WorldInfo'.static.GetWorldInfo();
	if (XComShell(WI.Game) != none)
	{
		return false;
	}
	if (`XCOMNETMANAGER.HasClientConnection() || class'CoopLink'.default.bReconnecting)
	{
		Held = (`XCOMNETMANAGER.HasClientConnection() ? "its connection to " : "its reconnect to ") $ class'CoopLink'.static.JoinTarget();
	}
	else if (`XCOMNETMANAGER.HasServerConnection())
	{
		Held = "its server open";
	}
	else if (class'CoopRole'.static.CoopActive())
	{
		Held = "a co-op campaign";
	}
	else
	{
		return false;
	}
	`log("guest: invite from" @ (Inviter != "" ? Inviter : "an unnamed host") @ "refused: this game plays on" @ WI.GetMapName()
		@ "with" @ Held $ "; a join to another host starts from the main menu, so the Steam session, the reconnect and"
		@ "the connection stay as they are",, 'CoopSteam');
	class'CoopLink'.default.InviteRefusedText = RefusedText(Inviter);
	class'CoopLinkTimer'.static.Ensure();
	return true;
}

// The refusal dialog's text (RefuseInvite)
static function string RefusedText(string Inviter)
{
	return (Inviter != "" ? Inviter : "A Steam friend") @ "invited you. Exit to the main menu first to join their campaign.";
}

function OnGameInviteAccepted(const out OnlineGameSearchResult InviteResult, bool bWasSuccessful)
{
	`log("guest: invite accepted ok=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful)
		@ "settings=" $ (InviteResult.GameSettings != none ? string(InviteResult.GameSettings.Class.Name) : "none")
		@ "host=" $ (InviteResult.GameSettings != none ? InviteResult.GameSettings.OwningPlayerName : "")
		@ "coop=" $ class'CoopHarness'.static.BoolStr(IsCoopInvite(InviteResult)),, 'CoopSteam');
	if (!bWasSuccessful || !IsCoopInvite(InviteResult))
	{
		`ONLINEEVENTMGR.OnGameInviteAccepted(InviteResult, bWasSuccessful);    // not ours: the game's own handling
		return;
	}
	PendingInvite = InviteResult;
	JoinCoopInvite(InviteResult.GameSettings.OwningPlayerName);
}

// A co-op invite (PendingInvite) from Inviter, its host's name: refused away from the main menu in a co-op campaign or
// with a connection (RefuseInvite); otherwise this game's old session ends and the invite's session joins.
function JoinCoopInvite(string Inviter)
{
	if (RefuseInvite(Inviter))
	{
		return;
	}
	ShowSteamLogs();
	// A guest still reconnecting to an old Steam id would fail an attempt every few seconds, and each failure reloads
	// the main menu, which destroys the session this invite joins (UIShell.InitScreen).
	class'CoopLink'.static.GuestStopTrying();
	if (OSS().GameInterface.GetGameSettings(SESSION_NAME) != none)
	{
		`log("guest: ending an old online session first",, 'CoopSteam');
		default.bOwnSession = false;
		OSS().GameInterface.AddDestroyOnlineGameCompleteDelegate(OnOldSessionGoneForJoin);
		if (OSS().GameInterface.DestroyOnlineGame(SESSION_NAME))
		{
			return;
		}
		OSS().GameInterface.ClearDestroyOnlineGameCompleteDelegate(OnOldSessionGoneForJoin);
		`log("guest: DestroyOnlineGame failed to start",, 'CoopSteam');
	}
	JoinInvite(PendingInvite);
}

function OnOldSessionGoneForJoin(name SessionName, bool bWasSuccessful)
{
	OSS().GameInterface.ClearDestroyOnlineGameCompleteDelegate(OnOldSessionGoneForJoin);
	`log("guest: old session" @ SessionName @ "ended=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful),, 'CoopSteam');
	JoinInvite(PendingInvite);
}

function JoinInvite(const out OnlineGameSearchResult InviteResult)
{
	OSS().GameInterface.AddJoinOnlineGameCompleteDelegate(OnJoinOnlineGameComplete);
	if (!OSS().GameInterface.JoinOnlineGame(0, SESSION_NAME, InviteResult))
	{
		OSS().GameInterface.ClearJoinOnlineGameCompleteDelegate(OnJoinOnlineGameComplete);
		`log("guest: JoinOnlineGame failed to start",, 'CoopSteam');
	}
}

function OnJoinOnlineGameComplete(name SessionName, bool bWasSuccessful)
{
	local string Resolved, Host, Port, Error;
	local int i;

	OSS().GameInterface.ClearJoinOnlineGameCompleteDelegate(OnJoinOnlineGameComplete);
	LogState("after joining");
	if (!bWasSuccessful || !OSS().GameInterface.GetResolvedConnectString(SessionName, Resolved))
	{
		`log("guest: join" @ SessionName @ "ok=" $ class'CoopHarness'.static.BoolStr(bWasSuccessful) @ "but no host address",, 'CoopSteam');
		return;
	}
	// "host:port?options" as XComShellPresentationLayer parses it
	i = InStr(Resolved, ":");
	Host = (i != -1) ? Left(Resolved, i) : Resolved;
	Port = (i != -1) ? Mid(Resolved, i + 1) : string(default.SteamPort);
	i = InStr(Host, "?");
	if (i != -1)
	{
		Host = Left(Host, i);
	}
	// through CoopLink, which remembers the host for reconnecting (the host closes the connection while it
	// builds each mission)
	if (!class'CoopLink'.static.GuestConnect(Host, int(Port), true))
	{
		Error = "no connection attempt (the CoopLink line before says why)";
	}
	`log("guest: connecting over Steam sockets to" @ Resolved @ "as host=" $ Host @ "port=" $ Port @ "error=" $ Error,, 'CoopSteam');
}

// CoopLink.GuestJoined, guest over Steam sockets: tell the host our Steam id and login name, so it can watch our
// P2P session (HostTick) and find our connection (HostGuestGone).
static function GuestSendSteamId(int Slot)
{
	local UniqueNetId Id;
	local array<byte> Params;

	if (OSS() == none || OSS().PlayerInterface == none || !OSS().PlayerInterface.GetUniquePlayerId(0, Id))
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(class'OnlineSubsystem'.static.UniqueNetIdToString(Id), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(class'CoopRoster'.static.LocalName(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSteamId", Params);
	`log("guest: told the host our Steam id",, 'CoopSteam');
}
