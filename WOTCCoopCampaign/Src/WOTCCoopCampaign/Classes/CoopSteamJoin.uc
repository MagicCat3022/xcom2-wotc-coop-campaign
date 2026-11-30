//---------------------------------------------------------------------------------------
//  FILE:    CoopSteamJoin.uc
//  PURPOSE: Joining by Steam invite (bSteamInvites, XComCoopCampaign.ini). DRAFT, off by default.
//           Lab-tested with one Steam account in two games (run 20261130-011508-steamprobe_invite):
//             - the host's session, lobby, Steam game server, server over Steam sockets and invite overlay work;
//             - a guest started with "+connect_lobby" takes the invite, joins the session once the lobby names
//               the game server, and connects over Steam sockets (@steamkickoff names it, in place of the
//               host's own lobby step, which needs a second account);
//             - co-op traffic works over that connection: the mod check, the roster, a 4.8 MB history in 16 paced
//               batches (1.5 s through the local Steam client) and the fingerprint barrier;
//             - the host notices a killed guest only after InitialConnectTimeout (180 s, XComEngine.ini). Steam
//               closes the P2P session 24 s after the kill, and the engine connection stays open until the timeout.
//           Untested, needs two accounts: the host's lobby step ("All players have joined", "Kicking off game"),
//           the invite click in Steam, a connection between two machines, and 3-4 players (the lobby holds 2).
//           Host (HostSteam): create an online session marked as co-op (squad cost and turn
//             time set to marker values, as Team Dragonpunk did), then a game server over Steam
//             sockets (URL option "steamsockets", like XComShellPresentationLayer does for
//             non-LAN games), then open the Steam invite overlay.
//           Guest: the game's own invite handler (XComOnlineEventMgr.OnGameInviteAccepted) sends
//             the player to the multiplayer lobby, so while enabled ours replaces it: a co-op
//             invite joins the session, resolves the host's address and connects over Steam
//             sockets; any other invite is passed on to the game's handler.
//           Direct IP (MPCreateServer / @connect) keeps working without any of this.
//           A plain Object (delegates on online interfaces must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopSteamJoin extends Object config(CoopCampaign);

const COOP_MARKER_SQUAD_COST = 7777777;
const COOP_MARKER_TURN_TIME = 7777;
const SESSION_NAME = 'Game';

var config bool bSteamInvites;
var config int SteamPort;
var config float ServerDelay;   // host: seconds from the session to the server over Steam sockets
var config bool bInited;   // config only so the default may be written

static function OnlineSubsystem OSS()
{
	return class'GameEngine'.static.GetOnlineSubsystem();
}

static function Init()
{
	local CoopSteamJoin Join;

	if (default.bInited || !default.bSteamInvites || OSS() == none || OSS().GameInterface == none)
	{
		return;
	}
	default.bInited = true;
	// The game suppresses the lobby, game server and P2P lines; a report from two real accounts needs them.
	class'WorldInfo'.static.GetWorldInfo().ConsoleCommand("unsuppress DevOnline", false);
	class'WorldInfo'.static.GetWorldInfo().ConsoleCommand("unsuppress DevNet", false);
	Join = new class'CoopSteamJoin';
	OSS().GameInterface.ClearGameInviteAcceptedDelegate(0, `ONLINEEVENTMGR.OnGameInviteAccepted);
	OSS().GameInterface.AddGameInviteAcceptedDelegate(0, Join.OnGameInviteAccepted);
	`log("Steam invites handled by co-op",, 'CoopSteam');
}

//---------------------------------------------------------------------------------------
// Host

static function bool HostSteam()
{
	local XComOnlineGameSettings Settings;
	local CoopSteamJoin Join;

	if (OSS() == none || OSS().GameInterface == none)
	{
		`log("host: no online subsystem",, 'CoopSteam');
		return false;
	}
	Init();
	// XComOnlineGameSettings is abstract ("Can't create object"); the game's own custom matches use this class. A
	// private match as the game makes one: private slots only, advertised to Steam (its lobby and game server).
	Settings = new class'XComOnlineGameSettingsDeathmatchUnranked';
	Settings.NumPublicConnections = 0;
	// 2, as the game's private match: the game's lobby holds 2 members, and its host sets the game server on the
	// lobby (which completes the guest's JoinOnlineGame) only when the member count equals a connection count
	// ("OnSteamLobbyChatUpdated: All players have joined", then "Kicking off game"). A third or fourth player needs
	// each guest to leave the lobby once connected.
	Settings.NumPrivateConnections = 2;
	Settings.SetNetworkType(eMPNetworkType_Private);
	Settings.bAllowInvites = true;
	Settings.bUsesPresence = true;
	Settings.bAllowJoinViaPresence = true;
	Settings.bAllowJoinInProgress = true;
	Settings.bIsLanMatch = false;
	Settings.SetMaxSquadCost(COOP_MARKER_SQUAD_COST);
	Settings.SetTurnTimeSeconds(COOP_MARKER_TURN_TIME);
	Join = new class'CoopSteamJoin';
	OSS().GameInterface.AddCreateOnlineGameCompleteDelegate(Join.OnCreateOnlineGameComplete);
	if (!OSS().GameInterface.CreateOnlineGame(0, SESSION_NAME, Settings))
	{
		OSS().GameInterface.ClearCreateOnlineGameCompleteDelegate(Join.OnCreateOnlineGameComplete);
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
		return;
	}
	// The session reports done before its Steam lobby and Steam game server exist; they follow within about 1.5 s.
	// The game's own private matches open their server 1 s after the session, too (OSSOnCreateUnrankedGameComplete).
	// The timer sits on the player controller: WorldInfo is static and refuses timers.
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().SetTimer(default.ServerDelay, false, nameof(OpenServer), self);
}

function OpenServer()
{
	local string Error;

	// through CoopLink, so the server is reopened over Steam sockets after a mission is built
	if (!class'CoopLink'.static.HostOpen(default.SteamPort, true))
	{
		Error = "CreateServer failed";
	}
	`log("host: server over Steam sockets port=" $ default.SteamPort @ "error=" $ Error,, 'CoopSteam');
	LogState("after hosting");
	if (Error == "" && OSS().PlayerInterfaceEx != none)
	{
		`log("host: invite overlay opened=" $ class'CoopHarness'.static.BoolStr(OSS().PlayerInterfaceEx.ShowInviteUI(0, "XCOM 2 co-op campaign")),, 'CoopSteam');
	}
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

//---------------------------------------------------------------------------------------
// Guest

static function bool IsCoopInvite(const out OnlineGameSearchResult InviteResult)
{
	local XComOnlineGameSettings Settings;

	Settings = XComOnlineGameSettings(InviteResult.GameSettings);
	return Settings != none && Settings.GetMaxSquadCost() == COOP_MARKER_SQUAD_COST && Settings.GetTurnTimeSeconds() == COOP_MARKER_TURN_TIME;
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
		Error = "CreateClient failed";
	}
	`log("guest: connecting over Steam sockets to" @ Resolved @ "as host=" $ Host @ "port=" $ Port @ "error=" $ Error,, 'CoopSteam');
}
