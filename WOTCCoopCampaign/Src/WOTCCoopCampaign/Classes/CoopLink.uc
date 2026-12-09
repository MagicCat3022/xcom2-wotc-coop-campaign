//---------------------------------------------------------------------------------------
//  FILE:    CoopLink.uc
//  PURPOSE: Owns the co-op connection: the host's server, a guest's connection to it, and
//           the hand-over around building a mission.
//
//           Why the host closes the connection while a mission is built: the engine's
//           IsSinglePlayerGame() is false whenever XComGameStateNetworkManager has a server or
//           connection open (test "netprobe", 2026-11-12: NetMode stays NM_Standalone; opening a
//           server flips single=false, closing it flips it back). Mission setup branches on it:
//           X2TacticalGameRuleset.SetupUnits spawns aliens only in single player, the parcel
//           manager spawns mission objectives only in single player, and the drop-ship intro and
//           mission intro are single-player only. With the server open the test mission had
//           "alien=0"; with it closed before launch, the same kind of mission had "alien=6".
//
//           Host:  OnPreMission (strategy, just before the map travel), or ModifyTacticalTransferStartState (a
//                  multi-part mission's next map) -> remember which guests
//                  were connected, close the server -> the mission is built as single player ->
//                  first unit actions (CoopTacticalRuleset) -> reopen the server on the same port ->
//                  guests reconnect -> once every guest that was connected at launch is back (or
//                  after WaitForGuestsSeconds) the mission history goes out (CoopTacticalNet); the
//                  soldiers of a guest not back yet wait for it with no time limit (CoopDropWait).
//                  A guest that joins later during the mission gets the mission history then.
//           Guest: when the connection to the host closes, keep trying to reconnect to the same
//                  address until it connects or the player presses Stop waiting (CoopLoadingScreen;
//                  no time limit). The guest goes back to the main menu (the game's
//                  ReturnToMPMainMenu, after a quiet second with the world paused: StartQuietLeave); it
//                  reconnects from there and loads the mission from there.
//                  Its hello names its old slot; the host gives it back if it is free (CoopJoin).
//                  (The join request URL carries only the player's name, so the slot cannot ride on it.)
//
//           Back to the Avenger (the same in reverse): when the host's ruleset enters EndTacticalGame
//                  the host sends the mission's result and summary numbers and closes the connection (the
//                  mission summary, the after action and the strategy transfer run as single player; each
//                  guest shows its own read-only copies of those screens: CoopMissionSummaryView, CoopDebrief);
//                  OnPostMission (strategy load) schedules the
//                  server to reopen ReturnReopenDelay later; once the mission's guests are back the
//                  campaign history goes out, each guest acknowledges it and the host answers
//                  "CoopEnterAvenger": the guest opens the Avenger with that history (as a guest
//                  entering the campaign, CoopSession.bEnterAsMirror).
//
//           A plain Object; its timers run on CoopLinkTimer (an Actor, one per map).
//---------------------------------------------------------------------------------------
class CoopLink extends Object config(CoopCampaign);

const KEPT_LOAD_CLOSE_DELAY = 0.5;    // seconds: the network manager sends queued commands on its next tick
const KEPT_LOAD_REOPEN_DELAY = 1.0;   // seconds: no new server opens in the frame its port's server closed in

var config int DefaultPort;                 // used when the server was opened some other way (console MPCreateServer)
var config float ReconnectInterval;         // guest: seconds between attempts
var config float JoinRetrySeconds;          // guest: how long a first join keeps trying
var config float JoinNoHistorySeconds;      // guest: slot given but no history this long: reconnect
var config float ConnectAnswerSeconds;      // guest: a connection attempt the host has not answered this long starts again
var config bool bPartialResend;              // host: after the first whole history, send later ones as a delta (experiment)
var config int WholeSendCount;              // host: whole histories sent this session (runtime)
var config int TestHoldJoinSends;           // test hook (host): skip the campaign send for this many joins on the Avenger
var config float WaitForGuestsSeconds;      // host: how long the mission, or the Avenger after it, waits for its guests before sending the history to those connected; the soldiers of a guest not back yet wait for it in the mission (CoopDropWait, no time limit)
var config bool bCloseForMissionBuild;      // host: close the connection while a mission is built (see above)
var config bool bAutoHostOnLoad;            // host: loading a co-op campaign's save opens the server again by itself
var config bool bShowHostDialog;            // host: the hosting dialog opens once the screen can take it (HostFirstMission, HostLoadedGame)

// runtime state (config only so the default may be written)
var config int HostPort;                    // host: port of the server we opened (0 = unknown)
var config bool bHostSteam;
var config bool bReopenPending;             // host: server closed for the mission build
var config bool bMissionRunning;            // host: the mission reached unit actions; joining guests get its history
var config bool bMissionHistorySent;
var config array<int> MissionSlots;         // host: guest slots connected when the mission launched
var config float WaitUntil;                 // host: give up waiting for MissionSlots at this time
var config bool bLoadClosed;               // host: the server closed for a load (HostCloseForLoad, CloseAfterKeptLoad), not open again yet
var config array<int> LoadSlots;           // host: guest slots connected when that load began
var config float LoadCloseAt;              // host: a save loaded with the server open (HostLoadedKeptOpen): it closes at this time
var config float LoadReopenAt;             // host: and opens again at this time
var config string LoadWhere;               // host: where that save loaded ("a mission", "the Avenger")
var config int MapLoads;                   // map changes of this game: each map's unload counts one (CoopWorldCleanup)
var config int ServerMapLoads;             // host: MapLoads when this game's server last opened (HostOpen)
var config string GuestHost;                // guest: address of the host we joined ("" = none)
var config int GuestPort;
var config bool bGuestSteam;
var config int WantSlot;                    // guest: slot to ask for when reconnecting (0 = any)
var config bool bReconnecting;
var config bool bForcePending;              // guest: CreateClient done, ForceConnectionAttempt on the next tick
var config int AttemptAt;                   // guest: wall clock (CoopDropWait.Clock) of the attempt the host has not answered yet (0 = none)
var config bool bTearDownPending;           // guest: drop the dead client connection on the next tick
var config int DropHow;                    // guest: how this game lost the host when it left the connection itself (DropHost; CoopMissionLoading.LEFT_*)
var config string DropReason;               // guest: why this game left the connection (DropHost; "": the host left)
var config bool bJoinRetry;                 // guest: first join not answered yet, try again until JoinRetryUntil
var config float JoinRetryUntil;           // wall clock (CoopMissionLoading.ClockSeconds): a failed attempt reloads the main menu, which resets Now()
var config string NoAnswerText;            // guest: the dialog's text after a first join got no answer, shown once the main menu is up
var config string InviteRefusedText;       // the dialog's text after a co-op Steam invite this game refused (CoopSteamJoin.RefuseInvite), shown once the map is settled
var config float JoinedAt;                  // guest: when the host gave us a slot or sent the last history batch (0 = not waiting for a history)
var config bool bHistorySinceJoin;
var config float ReturnReopenDelay;         // host: seconds after OnPostMission before the server reopens on the Avenger
var config bool bReturnPending;             // host: closed at the mission's end, the Avenger is loading
var config bool bReopenAfterReturn;         // host: back on the Avenger, reopen at ReopenAt
var config float ReopenAt;
var config bool bCampaignWait;              // host: reopened on the Avenger, waiting for the mission's guests
var config bool bCampaignSent;
var config float JoinCoalesceSeconds;       // host: a guest joining on the Avenger gets the campaign this long after its slot
var config bool bJoinSendPending;
var config float JoinSendAt;
var config float QuietLeaveSeconds;         // the world paused this long before a guest leaves for the main menu, and before every other map change from a running Avenger (CoopDeparture)
var config float LeaveAt;                   // guest: leave for the main menu at this time (0 = not leaving)
var config bool bLeaveHeld;                 // guest: the leave waits for the player to close the mission summary, the world not paused

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

// ---------------------------------------------------------------- host

// One server at a time: a second CreateServer while one is open put two servers on one port ("RedirectNetDriver failed to
// listen ... (10022)"), the engine then logged "Empty slot" thousands of times and crashed when a guest connected (live
// game 2026-12-05, crash log 711.34 and 714.58). The callers that open on a timer (CoopSteamJoin.OpenServer, the reopen
// on the Avenger in Tick) checked for an open server when they were scheduled, not when they run.
static function bool HostOpen(int Port, optional bool bSteam)
{
	local URL ServerURL;
	local string Error;

	if (`XCOMNETMANAGER.HasServerConnection())
	{
		`log("WARNING host: a server is open already on port" @ default.HostPort $ ": no second one opens on port" @ Port,, 'CoopLink');
		return false;
	}
	ServerURL.Port = Port;
	if (bSteam)
	{
		ServerURL.Op.AddItem("steamsockets");
	}
	class'CoopRoster'.static.ServerOpened();
	`XCOMNETMANAGER.CreateServer(ServerURL, Error);
	default.HostPort = Port;
	default.bHostSteam = bSteam;
	default.ServerMapLoads = default.MapLoads;    // opened on this map (ServerFromEarlierMap)
	`log("host: server opened on port" @ Port @ (bSteam ? "(steam)" : "") @ (Error != "" ? "error=" $ Error : ""),, 'CoopLink');
	class'CoopJoin'.static.Init();
	class'CoopLinkTimer'.static.Ensure();    // SweepNotices from now on
	// the host has the say on the Avenger from the start; guests ask for it (two-PC play test 2026-11-19: with
	// nobody holding it, both sides showed "Control: partner" and asking did nothing)
	if (!class'CoopSession'.default.bHasBaton && class'CoopSession'.default.BatonEpoch == 0)
	{
		`log("host: the host holds the baton from the start",, 'CoopLink');
		class'CoopSession'.static.SetBaton(true);
	}
	return Error == "";
}

// A save of a co-op campaign was loaded on this machine (Where: "the Avenger" from the HUD listener, "a mission"
// from CoopTacticalRuleset's first unit actions after a load). Only the host saves, so this machine hosts:
// open the server the way the co-op screen's "Host co-op" does, or over Steam sockets when this game's last server was
// a Steam one. Without this the guests could never come back after the host loaded a mid-mission save unless the
// host hosted again from the pause menu; the hosting dialog opens there too, for its address and "Invite a Steam
// friend". Not after a mission's own close/reopen (those reopen by themselves) and not
// while a server is open or starting. A load from the pause menu closed the server first (HostCloseForLoad): the game
// waits for the guests connected at that load (AwaitLoadGuests), and no hosting dialog opens, since they rejoin by
// themselves. A load that kept the server open with guests connected closes it now (HostLoadedKeptOpen).
// The HUD listener calls this at every Avenger HUD, also where no save loaded: a new campaign, and the return from a
// mission, whose server reopens on a timer (HostBackOnAvenger) while the game still streams the Avenger in, so a slow
// PC's HUD comes after the reopen and after its guests are back (run 20261207-193255-test_missionjoin_return-pw4843pt:
// the guest got the campaign, then a false "loading a save" and a rejoin). A server this map opened is no load's: it
// stays, and nothing of a load happens (ServerFromEarlierMap).
static function HostLoadedGame(string Where)
{
	local bool bAfterLoad;

	// waits of a game played before the load; a restart's load (its server closed for the build) keeps the waits the build carried over
	class'CoopDropWait'.static.Reset("a game was loaded", default.bReopenPending);
	if (default.bReopenPending || default.bReturnPending || default.bReopenAfterReturn)
	{
		`log("host: the server closed for a mission's build or return reopens by itself; no hosting again for the load on"
			@ Where,, 'CoopLink');
		return;
	}
	if (!default.bLoadClosed && HostClosesForLoad() && !ServerFromEarlierMap())
	{
		if (Where == "the Avenger")
		{
			`log("host: kept the server: first Avenger HUD after hosting on this map (the return's reopen, Host co-op),"
				@ "no save loaded with it open; guests connected:" @ SlotList(class'CoopRole'.default.ConnectedSlots),, 'CoopLink');
		}
		else
		{
			`log("host: kept the server: first unit actions after hosting on this map, no save loaded with it open;"
				@ "guests connected:" @ SlotList(class'CoopRole'.default.ConnectedSlots),, 'CoopLink');
		}
		return;
	}
	class'CoopJoin'.default.NewPlayerSlots.Length = 0;    // slots of the campaign played before the load
	bAfterLoad = default.bLoadClosed;
	default.bLoadClosed = false;
	if (!bAfterLoad && HostClosesForLoad() && class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		HostLoadedKeptOpen(Where);
		return;
	}
	if (!default.bAutoHostOnLoad && class'CoopRole'.static.CoopActive() && !class'CoopRole'.static.IsGuest())
	{
		`log("host: a co-op campaign loaded on" @ Where @ "does not host again: bAutoHostOnLoad is off",, 'CoopLink');
	}
	if (!default.bAutoHostOnLoad || !class'CoopRole'.static.CoopActive() || class'CoopRole'.static.IsGuest()
		|| `XCOMNETMANAGER.HasServerConnection() || class'CoopSteamJoin'.default.bStarting)
	{
		if (bAfterLoad && !class'CoopRole'.static.CoopActive())
		{
			DropLoadGuests("the save loaded on" @ Where @ "is no co-op campaign");
		}
		else if (bAfterLoad && !default.bAutoHostOnLoad)
		{
			DropLoadGuests("bAutoHostOnLoad is off");
		}
		else if (bAfterLoad)
		{
			DropLoadGuests("a server is open or starting");
		}
		return;
	}
	`log("host: co-op campaign loaded on" @ Where $ ": hosting again" $ (default.bHostSteam ? " over Steam" : ""),, 'CoopLink');
	if (default.bHostSteam)
	{
		class'CoopMenu'.static.StartCoop();
		class'CoopSteamJoin'.static.HostSteam(true);
	}
	else
	{
		class'CoopMenu'.static.HostFromAvenger();
	}
	if (bAfterLoad)
	{
		AwaitLoadGuests(Where);
	}
	if (Where == "a mission")
	{
		class'CoopDropWait'.static.AwaitSoldierOwners();
		if (bAfterLoad)
		{
			`log("host: no hosting dialog after a load from the pause menu: the guests of the load rejoin by themselves",, 'CoopLink');
		}
		else
		{
			AskHostDialog(Where);
		}
	}
}

// Host: the server is open for a co-op campaign, so a load closes it (HostCloseForLoad, HostLoadedKeptOpen).
static function bool HostClosesForLoad()
{
	return class'CoopRole'.static.CoopActive() && !class'CoopRole'.static.IsGuest() && `XCOMNETMANAGER.HasServerConnection();
}

// CoopWorldCleanup: this game's map unloads (a save load, a mission's launch or return, the main menu).
static function MapUnloaded()
{
	default.MapLoads++;
}

// HostLoadedGame: the open server came over a map change, so this map was reached with it open. Only a save loaded
// with the server open does that (the quick load key, another mod's load, @loadsaved): a mission's launch and return,
// a load from the pause menu and Exit to Main Menu close it before the map changes. False for a server opened on this
// map: the return's reopen, Host co-op, the co-op box's hosting. By the map count, not by the time of the HUD.
static function bool ServerFromEarlierMap()
{
	return default.ServerMapLoads != default.MapLoads;
}

// Host (UIScreenListener_CoopPauseMenu.LoadNow): the player loads a save from the pause menu, and the guests heard so
// (CoopLeaving.KIND_LOAD). The server closes as for a mission's build, and the guests rejoin from the main menu as they
// do after the host's Exit to Main Menu: the save may hold another day of the campaign, another map or another
// mission, which a guest gets whole only as a joining guest. With the server kept through the load (live game
// 2026-12-06), HostLoadedGame found it open and did not host again, and in a mission HostMissionReady sent the
// connected guest nothing, since the mission before the load had sent its history: the guest never got the loaded
// mission, while the host's game waited for it to load it. After the load HostLoadedGame hosts again and waits for
// these guests; a load that does not start opens the server again (HostReopenAfterFailedLoad).
static function HostCloseForLoad()
{
	if (!HostClosesForLoad())
	{
		return;
	}
	CloseForLoad();
	`log("host: loading a save from the pause menu: the server closed; the guests at the load rejoin once it has loaded:"
		@ SlotList(default.LoadSlots),, 'CoopLink');
}

// HostCloseForLoad, CloseAfterKeptLoad: the server closes with no roll call, and the guests connected now (LoadSlots)
// are the ones the game waits for once it is open again (AwaitLoadGuests).
static function CloseForLoad()
{
	local int Slot;

	default.LoadSlots.Length = 0;
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		default.LoadSlots.AddItem(Slot);
	}
	if (default.HostPort <= 0)
	{
		default.HostPort = default.DefaultPort;
	}
	class'CoopRole'.default.ConnectedSlots.Length = 0;    // first: a deliberate close needs no roll call
	class'CoopRole'.default.ConnectionSlots.Length = 0;
	`XCOMNETMANAGER.Disconnect();
	`XCOMNETMANAGER.ResetConnectionData();
	default.bLoadClosed = true;
}

// HostLoadedGame: a save loaded while the server stayed open with guests connected, which a load from the pause menu's
// Load screen never does (HostCloseForLoad): the quick load key (XComAutosaveMgr.DoQuickLoad) or a load by another
// mod or the harness (@loadsaved). The guests are still on the game played before the load, and they get the loaded
// mission or campaign whole only as joining guests: in run 20261207-012046-test_load_kept_contexts the guest never got
// the loaded mission (@waitfp timed out), as in the live game of 2026-12-06. As for a load from the pause menu, the
// guests hear that the host loads a save (CoopLeaving.KIND_LOAD) and rejoin from the main menu: the server closes once
// that word has left (CloseAfterKeptLoad) and opens again a second later (ReopenAfterKeptLoad). In a mission the
// guests' soldiers wait for them from now on (HostMissionReady).
static function HostLoadedKeptOpen(string Where)
{
	`log("host: closes the server: a save loaded on" @ Where @ "with the server open (not from the pause menu's Load screen);"
		@ "the guests on the game before the load rejoin once it closes and opens again:"
		@ SlotList(class'CoopRole'.default.ConnectedSlots),, 'CoopLink');
	class'CoopLeaving'.static.Announce(class'CoopLeaving'.const.KIND_LOAD);
	default.LoadWhere = Where;
	default.LoadCloseAt = Now() + KEPT_LOAD_CLOSE_DELAY;
	class'CoopLinkTimer'.static.Ensure();
}

// Tick, KEPT_LOAD_CLOSE_DELAY after HostLoadedKeptOpen: the server closes for the guests of the load.
static function CloseAfterKeptLoad()
{
	default.LoadCloseAt = 0;
	if (!HostClosesForLoad())
	{
		`log("host: no server to close after the load on" @ default.LoadWhere $ ": it closed meanwhile",, 'CoopLink');
		return;
	}
	CloseForLoad();
	default.LoadReopenAt = Now() + KEPT_LOAD_REOPEN_DELAY;
	`log("host: the server closed after the load on" @ default.LoadWhere $ "; it opens again in" @ int(KEPT_LOAD_REOPEN_DELAY)
		@ "s for the guests at the load:" @ SlotList(default.LoadSlots),, 'CoopLink');
}

// Tick, KEPT_LOAD_REOPEN_DELAY after CloseAfterKeptLoad: the server opens again, and the game waits for the guests of
// the load.
static function ReopenAfterKeptLoad()
{
	default.LoadReopenAt = 0;
	if (!default.bLoadClosed)
	{
		return;
	}
	ReopenForLoadGuests("a save loaded with the server open", default.LoadWhere);
}

// UIScreenListener_CoopPauseMenu.WatchLoad: the load this host closed its server for did not start (a question
// cancelled, a save that failed to read). The server opens again on this map, and the game waits for the guests of
// the load as after a load.
static function HostReopenAfterFailedLoad()
{
	if (!default.bLoadClosed)
	{
		return;
	}
	ReopenForLoadGuests("the load did not start", class'CoopSession'.static.InTactical() ? "the same mission" : "the same Avenger");
	if (class'CoopSession'.static.InTactical())
	{
		class'CoopDropWait'.static.AwaitSoldierOwners();
	}
}

// HostReopenAfterFailedLoad, ReopenAfterKeptLoad: the server closed for a load opens again on this map (Why).
static function ReopenForLoadGuests(string Why, string Where)
{
	default.bLoadClosed = false;
	HostOpen(default.HostPort, default.bHostSteam);
	`log("host:" @ Why $ ": the server reopened on this map",, 'CoopLink');
	AwaitLoadGuests(Where);
}

// HostLoadedGame, HostReopenAfterFailedLoad: the game waits for the guests connected at the load as for a mission's
// guests (MissionSlots): the mission or the campaign goes out once they are all back, or after WaitForGuestsSeconds
// (Tick), so that guests coming back one by one share one send.
static function AwaitLoadGuests(string Where)
{
	if (default.LoadSlots.Length == 0)
	{
		`log("host: no guest was connected at the load: guests come in as they join on" @ Where,, 'CoopLink');
		return;
	}
	default.MissionSlots = default.LoadSlots;
	default.LoadSlots.Length = 0;
	default.WaitUntil = Now() + default.WaitForGuestsSeconds;
	if (class'CoopSession'.static.InTactical())
	{
		default.bMissionHistorySent = false;
	}
	else
	{
		default.bCampaignSent = false;
		default.bCampaignWait = true;
	}
	`log("host: waiting for the guests connected at the load" @ SlotList(default.MissionSlots) @ "on" @ Where
		@ "for up to" @ int(default.WaitForGuestsSeconds) @ "s",, 'CoopLink');
	class'CoopLinkTimer'.static.Ensure();
}

// The guests connected at a load from the pause menu are not brought back (Why); their screens keep waiting for the host.
static function DropLoadGuests(string Why)
{
	`log("host: the guests connected at the load are not brought back:" @ Why $ "; guests" @ SlotList(default.LoadSlots),, 'CoopLink');
	default.bLoadClosed = false;
	default.LoadSlots.Length = 0;
}

// UIScreenListener_CoopMenu, the tactical HUD of a loaded map: a mission save that is no co-op campaign, loaded from the
// pause menu by a host (HostLoadedGame runs for co-op missions only).
static function HostLoadedMission()
{
	if (default.bLoadClosed && !class'CoopRole'.static.CoopActive())
	{
		DropLoadGuests("the save loaded in a mission is no co-op campaign");
	}
}

// X2DownloadableContentInfo.InstallNewCampaign: a new campaign starts on this machine (the new campaign screen, with or
// without the co-op box). It shares no mission, wait, player or notice with the game played before it, but the class
// defaults that hold them outlive map loads and the main menu: in the live game of 2026-12-05 a reopen left pending by a
// restarted mission opened a second server in the next new campaign's first mission (crash), and that campaign showed the
// old guest's "left the game" toast and a waiting notice of one of the old guest's shots. The main menu is no end of a
// session: the host's Exit to Main Menu is often a reload, and its guests keep reconnecting (CoopLeaving); a load drops
// what belongs to the game loaded over (HostLoadedGame). The kind and port of this game's last server stay: they are
// the player's, and the next hosting uses them.
static function ForgetCampaign()
{
	local string Dropped;

	// what of the game played before was still live (a stale reopen opened a second server once)
	if (default.bReopenPending)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "a reopen of the server for guests" @ SlotList(default.MissionSlots);
	}
	if (default.bMissionRunning)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "a running mission";
	}
	if (default.bReturnPending || default.bReopenAfterReturn || default.bCampaignWait || default.bJoinSendPending)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "a return or campaign send";
	}
	if (default.bShowHostDialog)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "a hosting dialog not opened yet";
	}
	if (class'CoopJoin'.default.NewPlayerSlots.Length > 0)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "new players' slots" @ SlotList(class'CoopJoin'.default.NewPlayerSlots);
	}
	default.bReopenPending = false;
	default.bMissionRunning = false;
	default.bMissionHistorySent = false;
	default.MissionSlots.Length = 0;
	default.WaitUntil = 0;
	default.bReturnPending = false;
	default.bReopenAfterReturn = false;
	default.ReopenAt = 0;
	default.bCampaignWait = false;
	default.bCampaignSent = false;
	default.bJoinSendPending = false;
	default.JoinSendAt = 0;
	default.bShowHostDialog = false;
	if (default.LoadCloseAt > 0 || default.LoadReopenAt > 0)
	{
		Dropped $= (Dropped == "" ? "" : ", ") $ "a close and reopen of the server after a load";
	}
	default.bLoadClosed = false;    // a load from the pause menu ends in HostLoadedGame, before any new campaign
	default.LoadSlots.Length = 0;
	default.LoadCloseAt = 0;
	default.LoadReopenAt = 0;
	class'CoopDropWait'.static.Reset("a new campaign");
	class'CoopJoin'.default.NewPlayerSlots.Length = 0;
	class'CoopRoster'.static.ForgetPlayers();
	class'CoopPresence'.static.Forget();
	`log("new campaign: the co-op state of the game played before is gone; dropped:" @ (Dropped == "" ? "nothing live" : Dropped),, 'CoopLink');
}

// CoopTacticalRuleset, host: the first unit actions of the first mission of a campaign started with the new campaign
// screen's co-op box ticked (CoopNewCampaign.TakeHostRequest). The mission was built as a single-player one: the
// campaign gets its co-op object now (with this mission's turn mode) and the server opens as after a load, over Steam
// sockets when this game's last server was a Steam one. The hosting dialog opens once the screen can take it
// (OpenHostDialog); in a mission the co-op panel is not drawn, so this is the host's one look at the address.
// After a Restart Mission of that mission (HostCloseForRestart) the server closed for the build is pending: the campaign
// gets its co-op object again here, and HostMissionReady, right after, reopens that server for the guests who were in
// the mission. Opening one here too would put a second server on the port.
static function HostFirstMission()
{
	if (class'CoopRole'.static.IsGuest() || `XCOMNETMANAGER.HasServerConnection() || class'CoopSteamJoin'.default.bStarting)
	{
		`log("host: the first mission does not host: this game is a guest, or its server is open or starting"
			@ "(guest=" $ class'CoopHarness'.static.BoolStr(class'CoopRole'.static.IsGuest())
			@ "server=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection()) $ ")",, 'CoopLink');
		return;
	}
	class'CoopMenu'.static.StartCoop();
	if (default.bReopenPending)
	{
		`log("host: the first mission was restarted: a co-op campaign again, its server reopens for the guests at launch" @ SlotList(default.MissionSlots),, 'CoopLink');
		return;
	}
	`log("host: the co-op box was ticked: hosting in the first mission" $ (default.bHostSteam ? " over Steam" : ""),, 'CoopLink');
	if (default.bHostSteam)
	{
		class'CoopSteamJoin'.static.HostSteam(false);
	}
	else
	{
		class'CoopMenu'.static.HostFromAvenger();
	}
	AskHostDialog("the first mission");
}

// HostFirstMission, HostLoadedGame: the hosting dialog opens once the screen can take it (OpenHostDialog, each second).
static function AskHostDialog(string Where)
{
	default.bShowHostDialog = true;
	class'CoopLinkTimer'.static.Ensure();
	`log("host: hosting dialog asked for in" @ Where $ "; it opens once the mission's HUD is up",, 'CoopLink');
}

// Each second: the hosting dialog HostFirstMission or HostLoadedGame asked for opens once the presentation layer is
// ready and, in a mission, its HUD is up.
static function OpenHostDialog()
{
	local XComPresentationLayerBase Pres;

	if (!default.bShowHostDialog)
	{
		return;
	}
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited || !Pres.IsPresentationLayerReady()
		|| !class'CoopMissionLoading'.static.MapSettled()
		|| (class'CoopSession'.static.InTactical() && (XComPresentationLayer(Pres) == none || XComPresentationLayer(Pres).m_kTacticalHUD == none)))
	{
		return;
	}
	default.bShowHostDialog = false;
	class'CoopMenu'.static.OpenHostScreen();
	`log("host: hosting dialog opened in the mission",, 'CoopLink');
}

// The host switches its server between direct IP and Steam sockets (CoopMenu), with nobody connected: close the
// server now, end the Steam session that goes with a Steam server, and drop a reopen that waits.
static function HostClose()
{
	class'CoopChat'.static.Reset();
	class'CoopAvengerFeed'.static.Reset();
	default.bReopenAfterReturn = false;
	default.bCampaignWait = false;
	if (default.bHostSteam)
	{
		class'CoopSteamJoin'.static.EndSession();
	}
	if (`XCOMNETMANAGER.HasServerConnection())
	{
		`XCOMNETMANAGER.Disconnect();
		`XCOMNETMANAGER.ResetConnectionData();
	}
	`log("host: server closed to switch" @ (default.bHostSteam ? "from Steam sockets" : "from direct IP"),, 'CoopLink');
}

// Host (UIScreenListener_CoopPauseMenu.OnRestartAnswer): Restart Mission builds the mission again. A mission built with
// a connection open is a multiplayer one (see the top of this file), so the server closes as for a launch and reopens
// at the first turn. The restart cuts the history back to the mission's start state: in the first mission of a campaign
// started with the co-op box, the co-op object came later (HostFirstMission), so the rebuilt mission asks for it again
// (CoopNewCampaign.HostAgainAfterRestart). Without that, the rebuilt mission ran solo and its pending reopen outlived
// it (live game 2026-12-05).
static function HostCloseForRestart()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_CoopCampaign Coop;

	if (class'CoopRole'.static.IsGuest())
	{
		return;    // HostCloseForMission would reset a guest's mission state
	}
	`log("host: Restart Mission: the server closes while the mission is built again",, 'CoopLink');
	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	HostCloseForMission(XComGameState_MissionSite(History.GetGameStateForObjectID(BattleData.m_iMissionID)));
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop != none && History.GetGameStateForObjectID(Coop.ObjectID,, History.FindStartStateIndex()) == none)
	{
		class'CoopNewCampaign'.static.HostAgainAfterRestart();
	}
}

// X2DownloadableContentInfo.OnPreMission or ModifyTacticalTransferStartState: the start state is built, the map
// travel follows. A transfer names the mission it builds (ActiveMission), which the site's own mission is not.
static function HostCloseForMission(XComGameState_MissionSite MissionState, optional name ActiveMission)
{
	local int Slot;
	local array<byte> Params;

	if (default.bReopenPending)
	{
		`log("host: a reopen still pending from an earlier build is dropped: that mission is gone; its guests"
			@ SlotList(default.MissionSlots),, 'CoopLink');
	}
	default.bReopenPending = false;    // a reopen of an earlier build: that mission is gone (a stale one opened a second server)
	// a transfer to the next map or a restart (the mission runs) carries its waits over to the new map
	class'CoopDropWait'.static.Reset("a mission's build", default.bMissionRunning);
	default.bMissionRunning = false;
	default.bMissionHistorySent = false;
	default.MissionSlots.Length = 0;
	class'CoopTacticalNet'.static.ForgetRelay();
	if (class'CoopRole'.static.IsGuest() && class'CoopRole'.static.CoopActive())
	{
		// only the host builds missions (forced ones go to it: CoopClockHandOver); this one is the guest's alone
		`log("guest: OnPreMission on a guest: this copy builds a mission the host does not have",, 'CoopLink');
	}
	if (!default.bCloseForMissionBuild || !class'CoopRole'.static.CoopActive() || class'CoopRole'.static.IsGuest()
		|| !`XCOMNETMANAGER.HasServerConnection())
	{
		if (class'CoopRole'.static.CoopActive() && !class'CoopRole'.static.IsGuest())
		{
			`log("host: the mission is built with no server to close (server=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection())
				@ "close for build=" $ class'CoopHarness'.static.BoolStr(default.bCloseForMissionBuild) $ "): no guest is brought in at its first turn",, 'CoopLink');
		}
		return;
	}
	default.MissionSlots.Length = 0;
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		default.MissionSlots.AddItem(Slot);
	}
	if (default.HostPort <= 0)
	{
		default.HostPort = default.DefaultPort;
	}
	// the guests' loading screen (CoopMissionLoading) with the mission's turn mode, and their drop-ship briefing
	// (CoopBriefingStart) with the mission; it arrived before the close in every test run
	Params = class'CoopMissionLoading'.static.LaunchParams(MissionState, class'CoopTactical'.static.TurnModeName(), ActiveMission);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionBuilding", Params);
	class'CoopRole'.default.ConnectedSlots.Length = 0;    // first: a deliberate close needs no roll call
	class'CoopRole'.default.ConnectionSlots.Length = 0;
	`XCOMNETMANAGER.Disconnect();
	`XCOMNETMANAGER.ResetConnectionData();
	default.bReopenPending = true;
	`log("host: connection closed while the mission is built (single player); guests at launch:" @ SlotList(default.MissionSlots)
		@ "single=" $ class'CoopHarness'.static.BoolStr(class'Engine'.static.GetEngine().IsSinglePlayerGame()),, 'CoopLink');
}

// CoopTacticalRuleset, host: the first unit actions of a co-op mission on this map. bLoaded: the ruleset came through
// LoadTacticalGame (bLoadingSavedGame), which a save loaded inside a mission and a Restart Mission both take. The load
// goes first: a restart's server reopen is pending, so HostLoadedGame does nothing there but its reset, and the wait for
// the mission's guests that HostMissionReady starts next stays. Called the other way round, the load's reset dropped that
// wait at once (v0.2.8 candidate): a guest's group whose turn came before its player was back was played by the host.
static function HostMissionStart(bool bLoaded)
{
	if (bLoaded)
	{
		HostLoadedGame("a mission");
	}
	HostMissionReady();
}

// HostMissionStart: the mission's guests come in. A mission built with the server closed reopens it and waits for the
// guests that were connected at its launch; guests still connected get the mission now, unless they are on the game
// played before a load (HostLoadedKeptOpen). First the waits that a transfer to this map or a restart carried over go
// on (CoopDropWait.ResumeAway): a guest away at the map change is still awaited here.
static function HostMissionReady()
{
	default.bMissionRunning = true;
	class'CoopDropWait'.static.ResumeAway();
	if (default.LoadCloseAt > 0)
	{
		class'CoopDropWait'.static.AwaitSoldierOwners();
		`log("host: mission ready after a load with the server open: the guests get it once they rejoin,"
			@ "not on the connection of the game before the load",, 'CoopLink');
		return;
	}
	if (default.bReopenPending)
	{
		default.bReopenPending = false;
		HostOpen(default.HostPort, default.bHostSteam);
		default.WaitUntil = Now() + default.WaitForGuestsSeconds;
		`log("host: mission built, server reopened; waiting for guests" @ SlotList(default.MissionSlots),, 'CoopLink');
		class'CoopDropWait'.static.AwaitMissionGuests(default.MissionSlots);
		class'CoopLinkTimer'.static.Ensure();
		return;
	}
	if (class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		class'CoopDropWait'.static.AwaitMissionGuests(class'CoopRole'.default.ConnectedSlots);
		HostSendMissionOnce();
		return;
	}
	if (default.MissionSlots.Length > 0 && !default.bMissionHistorySent)
	{
		`log("host: mission ready with no guest connected: the mission goes out once the guests" @ SlotList(default.MissionSlots)
			@ "are back, or when the wait ends",, 'CoopLink');
		return;
	}
	`log("host: mission ready with no server reopen pending and no guest connected: guests come in as they join"
		@ "(server=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection()) $ ")",, 'CoopLink');
}

// CoopTacticalRuleset, host: the mission is over (EndTacticalGame).
static function HostCloseForReturn()
{
	local int Slot;

	default.bMissionRunning = false;
	class'CoopDropWait'.static.Reset("the mission's end");
	class'CoopTacticalNet'.static.ForgetRelay();
	if (!class'CoopRole'.static.CoopActive() || class'CoopRole'.static.IsGuest() || !`XCOMNETMANAGER.HasServerConnection())
	{
		return;
	}
	default.MissionSlots.Length = 0;
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		default.MissionSlots.AddItem(Slot);
	}
	if (default.HostPort <= 0)
	{
		default.HostPort = default.DefaultPort;
	}
	class'CoopMissionReport'.static.SendReturning();    // the mission's result and summary numbers, for the guests' summary and return screen
	class'CoopRole'.default.ConnectedSlots.Length = 0;    // first: a deliberate close needs no roll call
	class'CoopRole'.default.ConnectionSlots.Length = 0;
	`XCOMNETMANAGER.Disconnect();
	`XCOMNETMANAGER.ResetConnectionData();
	default.bReturnPending = true;
	`log("host: mission over: connection closed for the return to the Avenger; guests in the mission:" @ SlotList(default.MissionSlots),, 'CoopLink');
}

// X2DownloadableContentInfo.OnPostMission: called while the Avenger loads after a mission.
static function HostBackOnAvenger()
{
	if (!default.bReturnPending)
	{
		return;
	}
	default.bReturnPending = false;
	default.bReopenAfterReturn = true;
	default.ReopenAt = Now() + default.ReturnReopenDelay;
	`log("host: back on the Avenger; the server reopens in" @ int(default.ReturnReopenDelay) @ "s",, 'CoopLink');
	class'CoopLinkTimer'.static.Ensure();
}

static function HostSendCampaignOnce()
{
	if (default.bCampaignSent)
	{
		return;
	}
	default.bCampaignSent = true;
	default.bCampaignWait = false;
	`log("host: guests back" @ SlotList(class'CoopRole'.default.ConnectedSlots) @ "of" @ SlotList(default.MissionSlots) @ ": sending the campaign",, 'CoopLink');
	class'CoopTacticalNet'.static.HostSendCampaign();
}

// CoopJoin, host: a guest got its slot.
static function HostGuestJoined(int Slot)
{
	if (default.bCampaignWait && !class'CoopSession'.static.InTactical())
	{
		if (AllMissionSlotsBack())
		{
			HostSendCampaignOnce();
		}
		return;
	}
	if (!class'CoopSession'.static.InTactical())
	{
		HostJoinedOnAvenger(Slot);
		return;
	}
	if (!default.bMissionRunning)
	{
		return;
	}
	if (default.bMissionHistorySent)
	{
		// a guest joining a running mission (late, or after losing its connection)
		`log("host: player" @ Slot @ "joined the running mission: sending the mission history",, 'CoopLink');
		class'CoopTacticalNet'.static.HostSendMission();
		return;
	}
	if (AllMissionSlotsBack())
	{
		HostSendMissionOnce();
	}
}

// A guest joined while the host is on the Avenger: send it the campaign and bring it in ("CoopEnterAvenger").
// (The test runner used to do this with the console command MPSendHistory and the bot's @mirror.) With the mod check
// on, CoopJoin.OnModsResult sends the campaign once the mods match instead.
static function HostJoinedOnAvenger(int Slot)
{
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none || class'CoopJoin'.default.bGateJoinOnMods)
	{
		return;
	}
	if (default.TestHoldJoinSends > 0)
	{
		// for the test of the guest's no-history watchdog (scenario joinwatchdog); 0 in normal play
		default.TestHoldJoinSends--;
		`log("host: test: holding the campaign for player" @ Slot @ "(TestHoldJoinSends)",, 'CoopLink');
		return;
	}
	`log("host: player" @ Slot @ "joined on the Avenger: the campaign goes out" @ SendInWords(ScheduleJoinSend()),, 'CoopLink');
}

// Host on the Avenger: the campaign goes out to a guest that joined (FastTick sends it at JoinSendAt). Guests joining
// together share one send, JoinCoalesceSeconds after the last of them; a join with no other join or campaign send under
// way gets it at once. The fixed wait took 4.2 s from slot to send (median of 986 lab joins of 2026-12-06 and 07).
// Returns the seconds to the send.
static function float ScheduleJoinSend()
{
	local float Delay;

	Delay = (default.bJoinSendPending || class'CoopJoin'.static.JoinsUnderWay()
		|| CampaignOnItsWay()) ? default.JoinCoalesceSeconds : 0.0;
	default.bJoinSendPending = true;
	default.JoinSendAt = Now() + Delay;
	class'CoopLinkTimer'.static.Ensure();
	return Delay;
}

static function string SendInWords(float Delay)
{
	return Delay > 0 ? "in" @ int(Delay) @ "s (another join or campaign send is under way)" : "now";
}

// Host: a campaign send is under way: held for a join's mod check (CoopTacticalNet.HoldSend), announced and not written
// yet, or written and not acknowledged by every guest. A story movie waits for it (CoopNarrativeMgr.HoldForGuests).
static function bool CampaignOnItsWay()
{
	return class'CoopTacticalNet'.default.CampaignAckSlots.Length > 0 || class'CoopTacticalNet'.default.HeldSend == "campaign"
		|| class'CoopTacticalNet'.default.AnnouncedKinds.Find("campaign") != INDEX_NONE;
}

static function bool AllMissionSlotsBack()
{
	local int Slot;

	foreach default.MissionSlots(Slot)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
		{
			return false;
		}
	}
	return true;
}

static function HostSendMissionOnce()
{
	if (default.bMissionHistorySent)
	{
		return;
	}
	default.bMissionHistorySent = true;
	`log("host: guests back" @ SlotList(class'CoopRole'.default.ConnectedSlots) @ "of" @ SlotList(default.MissionSlots) @ ": sending the mission",, 'CoopLink');
	class'CoopTacticalNet'.static.HostSendMission();
}

// ---------------------------------------------------------------- guest

static function bool GuestConnect(string Host, int Port, optional bool bSteam)
{
	// The engine holds one client connection: a CreateClient with one open failed ("WinSock: binding to port 0 failed
	// (10022)"), and the join kept trying the new host until the old connection closed. When the player then left the
	// campaign it played, that join took this game into the new host's campaign from the main menu, with no join screen
	// (run 20261208-205905-test_recenthosts-guzrntwd, B at 37.02, 42.37 and 46.19). In a campaign or a mission this game
	// plays with its connection: a join to another host starts from the main menu. On the main menu the connection is a
	// join or a wait for a host that left, which this join replaces, as Cancel ends it.
	if (`XCOMNETMANAGER.HasClientConnection())
	{
		if (XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none)
		{
			`log("guest: no attempt at" @ Host $ ":" $ Port $ ": this game plays on" @ class'WorldInfo'.static.GetWorldInfo().GetMapName()
				@ "with its connection to" @ default.GuestHost $ ":" $ default.GuestPort $ "; a join to another host starts from the main menu",, 'CoopLink');
			return false;
		}
		GuestStop("a join to" @ Host $ ":" $ Port @ "replaces the connection to" @ default.GuestHost $ ":" $ default.GuestPort);
	}
	if (Host != default.GuestHost || Port != default.GuestPort || bSteam != default.bGuestSteam)
	{
		class'CoopDebrief'.static.Forget();    // another host's campaign: no post-mission screens of the last one
	}
	default.GuestHost = Host;
	default.GuestPort = Port;
	default.bGuestSteam = bSteam;
	default.NoAnswerText = "";
	// the slot this guest had with this host (its soldiers), 0 for a host it never joined
	default.WantSlot = class'CoopGuestMemory'.static.SlotFor(Host, Port);
	if (default.WantSlot > 0)
	{
		`log("guest: asks for player slot" @ default.WantSlot $ ", remembered for" @ Host $ ":" $ Port,, 'CoopLink');
	}
	else
	{
		// a Steam host is remembered by its server's Steam id, which changes with each Steam session: the host's list of
		// the campaign's players gives such a guest its slot by name (CoopJoin.HostOnHello)
		`log("guest: no slot remembered for" @ Host $ ":" $ Port @ "(" $ class'CoopGuestMemory'.default.Hosts.Length
			@ "hosts remembered): asks for any slot",, 'CoopLink');
	}
	class'CoopJoin'.default.bRefused = false;    // a refusal of an earlier join: GuestLostHost reads this join's
	class'CoopJoin'.static.Init();
	// a first join retries like a reconnect (the host's server may not be open yet; before 2026-11-15 a failed
	// first attempt left the guest on the main menu for good)
	if (!default.bReconnecting)
	{
		default.bJoinRetry = true;
		default.JoinRetryUntil = class'CoopMissionLoading'.static.ClockSeconds() + default.JoinRetrySeconds;
		class'CoopMissionLoading'.static.BeginConnect(bSteam ? "the host over Steam" : Host $ ":" $ Port);
	}
	return TryConnect();
}

// The player stopped a join or the wait for a host that left (the loading screen's Cancel or Stop waiting), or a first
// join got no answer in JoinRetrySeconds: no more connection attempts, no connection, no loading screen. On the main
// menu the campaign this machine held goes too, as the pause menu's Exit to main menu leaves it; on the Avenger the
// way to the main menu (StartQuietLeave) is under way.
static function GuestStop(string Why)
{
	class'CoopChat'.static.Reset();
	class'CoopAvengerFeed'.static.Reset();
	default.bJoinRetry = false;
	default.bReconnecting = false;
	default.bForcePending = false;
	default.AttemptAt = 0;
	default.JoinedAt = 0;
	default.GuestHost = "";    // first: the connection's close below starts no reconnect (GuestLostHost)
	class'CoopDebrief'.static.Forget();
	class'CoopMissionLoading'.static.End(Why);
	if (`XCOMNETMANAGER.HasClientConnection())
	{
		`XCOMNETMANAGER.Disconnect();
		`XCOMNETMANAGER.ResetConnectionData();
	}
	if (XComShell(class'WorldInfo'.static.GetWorldInfo().Game) != none)
	{
		`XCOMHISTORY.ResetHistory();
	}
	`log("guest: stopped (" $ Why $ "): no more connection attempts",, 'CoopLink');
}

// "a.b.c.d" as one unsigned decimal number (192.168.1.20 -> "3232235796"), the form CreateClient needs.
// UnrealScript ints are signed 32-bit: packing the octets into one int made every address from 128.0.0.0 up
// negative ("-1062731500"), which the driver then tried to resolve as a host name and failed (error 11001,
// two-PC rehearsal 2026-11-15; only 127.0.0.1 had worked). So the number is built in base 10000.
static function string DecimalIPv4(string Dotted)
{
	local array<string> Octets;
	local int Hi, Lo;
	local string LoText;

	Octets = SplitString(Dotted, ".", true);
	if (Octets.Length != 4)
	{
		return Dotted;
	}
	// a*16777216 = a*1677*10000 + a*7216; the other three octets are below 16777216
	Hi = int(Octets[0]) * 1677;
	Lo = int(Octets[0]) * 7216 + int(Octets[1]) * 65536 + int(Octets[2]) * 256 + int(Octets[3]);
	Hi += Lo / 10000;
	Lo = Lo % 10000;
	if (Hi == 0)
	{
		return string(Lo);
	}
	LoText = string(Lo);
	while (Len(LoText) < 4)
	{
		LoText = "0" $ LoText;
	}
	return string(Hi) $ LoText;
}

// Host is a dotted IPv4 address (converted to the decimal form CreateClient needs) or a Steam id.
static function bool TryConnect()
{
	local URL ClientURL;
	local string Error;

	if (class'CoopRole'.default.bIgnoreRollCalls)
	{
		`log("guest: no connection attempt: this game hangs (@ignorerollcalls)",, 'CoopLink');
		return false;
	}
	if (default.bGuestSteam)
	{
		ClientURL.Host = default.GuestHost;
		ClientURL.Op.AddItem("steamsockets");
	}
	else
	{
		ClientURL.Host = DecimalIPv4(default.GuestHost);
	}
	ClientURL.Port = default.GuestPort;
	// A connection attempt that fails sends the game back to the main menu ("Failed; returning to Entry"). From
	// the main menu with the Firaxis Live login screen open, that reload asserted (UnGame.cpp:3107, run
	// missionend-20261112-204239, where the host had hung at start-up). Clear its delegates first.
	class'CoopTacticalNet'.static.ClearShellLiveDelegates();
	// a welcome or mod list held from an earlier attempt is not this attempt's (CoopJoin's header)
	class'CoopJoin'.default.bHelloDue = false;
	class'CoopModCheck'.default.bAnswerAtJoin = false;
	// The clock starts with the attempt, before CreateClient: on a local link the engine's join (CoopJoin.OnPlayerJoined
	// clears the clock) can come before the next tick's forced attempt, and a clock set after the join drops a working
	// connection ConnectAnswerSeconds later (run 20261208-152113-test_relay_rejoin-_f9vvnjj, C at 45.78).
	default.AttemptAt = Max(1, class'CoopDropWait'.static.Clock());
	`XCOMNETMANAGER.CreateClient(ClientURL, Error);
	default.bForcePending = true;    // the connection attempt goes out on the next tick (as the harness did after 0.25 s)
	class'CoopLinkTimer'.static.Ensure();
	`log("guest: connecting to" @ default.GuestHost $ ":" $ default.GuestPort @ "slot wanted=" $ default.WantSlot @ (Error != "" ? "error=" $ Error : ""),, 'CoopLink');
	return Error == "";
}

// CoopJoin, guest: the connection to the host closed. Slot is the one we had.
static function GuestLostHost(int Slot)
{
	local string Reason;
	local int HostKind, How;

	Reason = default.DropReason;
	How = default.DropHow;
	default.DropReason = "";
	class'CoopHeartbeat'.static.Forget(class'XComGameState_CoopCampaign'.const.SLOT_HOST);    // its beats came on this connection
	// a close for a mission build or the way back is planned; any other one sends this game's log at the next join
	class'CoopGuestLogLink'.static.HostLost(class'CoopMissionLoading'.static.WaitsForConnection());
	HostKind = class'CoopLeaving'.static.TakeHostKind();
	if (default.GuestHost == "" || class'UIScreenListener_CoopCampaignEnd'.static.CampaignOver())
	{
		return;
	}
	if (!class'CoopRole'.static.CoopActive())
	{
		// a guest that joins from the main menu has no co-op campaign yet. Before the host's slot the join keeps
		// trying by itself (bJoinRetry; Slot 0 for a reconnect not answered yet), and a refused join ends with its
		// dialog (CoopJoin.bRefused): its join screen goes with the connection.
		if (default.bJoinRetry || Slot <= 0 || class'CoopJoin'.default.bRefused)
		{
			if (class'CoopMissionLoading'.default.bJoin && !default.bJoinRetry)
			{
				class'CoopMissionLoading'.static.End("the connection to the host closed during the join");
			}
			return;
		}
		// No loading screen: this game left the campaign itself (the credits' Back after a lost campaign, the pause
		// menu's exit) and the host's close came after (run 20261208-170037-test_doomloss-ebsg44el: the guest
		// reconnected from the main menu after the credits). A join and a wait for a host that left both keep the
		// screen up; bJoin is no help, as the "host left" screen clears it and a rejoin keeps that screen.
		if (!class'CoopMissionLoading'.default.bActive)
		{
			`log("guest: lost the host with no co-op campaign and no join under way (this game left the campaign): no rejoin",, 'CoopLink');
			return;
		}
		// The host gave this join its slot and closed before the campaign came: it loads a save, went to the main
		// menu, or its game closed. The guest waits for it as a guest of the campaign does, on the "host left" screen
		// with Stop waiting, and rejoins. Before 2026-12-07 the join screen went and the guest sat on the main menu with
		// no join under way (run 20261207-191326-test_saveload, guest: "this game rejoins once the save has loaded",
		// then nothing).
		if (HostKind == class'CoopLeaving'.const.KIND_QUIT)
		{
			`log("guest: the host quit the game during the join, before the campaign came: no rejoin",, 'CoopLink');
			class'CoopMissionLoading'.static.End("the host quit the game during the join");
		}
		else
		{
			`log("guest: lost the host during the join, before the campaign came, as player" @ Slot
				$ (HostKind == class'CoopLeaving'.const.KIND_LOAD ? " (it loads a save)"
					: (HostKind == class'CoopLeaving'.const.KIND_MENU ? " (it went to the main menu)" : ""))
				$ ": waits for the host and rejoins, as a guest whose host left",, 'CoopLink');
		}
	}
	if (Slot > 0)
	{
		default.WantSlot = Slot;
	}
	default.bTearDownPending = true;
	class'CoopPresence'.static.PlayerLeft(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	class'CoopLinkTimer'.static.Ensure();
	if (HostKind == class'CoopLeaving'.const.KIND_QUIT)
	{
		class'CoopLeaving'.static.HostQuit();    // the teardown leaves the map; the main menu says why
		return;
	}
	default.bReconnecting = true;
	// The loading screen's first step has no connection by plan (the mission's build, the way back, a rejoin not answered
	// yet). From its second step on the host had taken this game back, and a close is the host leaving: with the
	// launch's screen kept there, the guest showed no "host left" screen and loaded the mission alone 20 s later (run
	// 20261207-025415-test_mission_load_cut[quit], CoopMissionLoading.CheckLoadOverdue).
	if (class'CoopMissionLoading'.static.WaitsForConnection())
	{
		`log("guest: the connection closed in the loading screen's first step (the mission's build, the way back,"
			@ "or a rejoin not answered yet): the screen stays",, 'CoopLink');
	}
	else
	{
		// this game left the connection itself (DropHost: Reason says why), or the host's word decides how the
		// screen tells it
		if (Reason == "")
		{
			How = HostKind == class'CoopLeaving'.const.KIND_MENU ? class'CoopMissionLoading'.const.LEFT_MENU
				: (HostKind == class'CoopLeaving'.const.KIND_LOAD ? class'CoopMissionLoading'.const.LEFT_LOAD
				: class'CoopMissionLoading'.const.LEFT_CLOSED);
		}
		class'CoopMissionLoading'.static.BeginHostLeft(How, Reason);    // the screen says it: no toast
	}
	`log("guest: lost the host (a mission is built without connection, or it left); reconnecting with no time limit, until it connects or the player presses Stop waiting, as player" @ default.WantSlot,, 'CoopLink');
}

// Guest: the host counts as lost (CoopHeartbeat, or the no-history watchdog in Tick). The teardown in Tick closes the
// connection, and CoopJoin's close handler runs GuestLostHost. Not GuestLostHost from here: it does nothing for a guest
// with no co-op campaign and no slot, as a reconnect not answered yet (joinwatchdog 2026-11-17, a guest on the main
// menu waiting for its first campaign: no reconnect followed). How: CoopMissionLoading.LEFT_SILENT for a host that went silent,
// LEFT_HERE when this game left a host that is still there; Reason: what the "host left" screen and the status line
// say, naming the host.
static function DropHost(int How, string Reason)
{
	default.DropHow = How;
	default.DropReason = Reason;
	default.JoinedAt = 0;
	default.bReconnecting = true;
	default.bTearDownPending = true;
	class'CoopLinkTimer'.static.Ensure();
}

// CoopHeadquartersController, guest on the Avenger: the game reports the lost connection after CoopJoin's
// ConnectionClosed handler ran GuestLostHost. True when CoopLink takes over the way to the main menu.
static function bool GuestLostHostOnAvenger()
{
	return default.GuestHost != "" && default.HostPort == 0
		&& (default.bReconnecting || class'CoopLeaving'.default.EndedBy != "" || class'UIScreenListener_CoopCampaignEnd'.static.CampaignOver())
		&& class'CoopRole'.static.CoopActive()
		&& XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) != none;
}

// Guest: leave the Avenger or the mission map for the main menu without racing the audio thread. A matinee
// sound (InterpTrackAkEvent) posted in the last frames before a map unload calls back from Wwise's thread
// (callback type 8, probably AK_Duration), and the game's handler for it reads the world, which is null while the map unloads:
// the guest died silently (XCom2.exe+0x6d0695, thread AK::EventManager). Pausing the world stops Kismet and
// matinee updates, so nothing new is posted; after QuietLeaveSeconds the callbacks already queued are done. Every other
// map change from a running Avenger waits the same way (CoopDeparture). On the mission map with the guest's mission
// summary up (CoopMissionSummaryView) the world runs under the summary, as under the host's own, and the pause and the
// leave wait for its close (FastTick): its player leaves with its Continue.
static function StartQuietLeave(string Where)
{
	default.LeaveAt = Now() + default.QuietLeaveSeconds;
	if (class'CoopMissionSummaryView'.static.IsUp())
	{
		default.bLeaveHeld = true;
		`log("guest: the leave for the main menu waits for the player to close the mission summary",, 'CoopLink');
	}
	else
	{
		class'CoopDeparture'.static.PauseWorld();
		`log("guest: leaving the" @ Where @ "for the main menu in" @ default.QuietLeaveSeconds @ "s, world paused=" $ (class'WorldInfo'.static.GetWorldInfo().Pauser != none),, 'CoopLink');
	}
	class'CoopLinkTimer'.static.Ensure();
}

static function FinishQuietLeave()
{
	local WorldInfo WI;

	default.LeaveAt = 0;
	default.bLeaveHeld = false;
	WI = class'WorldInfo'.static.GetWorldInfo();
	if (XComHeadquartersGame(WI.Game) != none)
	{
		`log("guest: leaving the Avenger now",, 'CoopLink');
		// what the game's own lost-connection handling does (XComPlayerController.OnDestroyedOnlineGame)
		`ONLINEEVENTMGR.ReturnToMPMainMenu(QuitReason_OpponentDisconnected);
	}
	else
	{
		`log("guest: leaving the mission map now",, 'CoopLink');
		WI.GetALocalPlayerController().ConsoleCommand("disconnect");
	}
}

// CoopJoin, guest: the host gave us a slot (the wanted one if it was free).
static function GuestJoined(int Slot)
{
	default.bJoinRetry = false;
	default.JoinedAt = Now();
	class'CoopHeartbeat'.static.HostJoined();
	class'CoopTacticalNet'.static.HostConnected();
	default.bHistorySinceJoin = false;
	if (default.bReconnecting)
	{
		default.bReconnecting = false;
		if (!class'CoopMissionLoading'.default.bActive)
		{
			class'CoopRoster'.static.Toast(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) @ "is back");
		}
		`log("guest: reconnected, given player" @ Slot,, 'CoopLink');
	}
	default.WantSlot = Slot;
	class'CoopMissionLoading'.static.BeginJoin();    // a join from the main menu, with no launch or return under way
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_JOINING, "the host took us back");
	`log("guest: playing as player" @ Slot,, 'CoopLink');
	class'CoopGuestMemory'.static.Remember(default.GuestHost, default.GuestPort, Slot, default.bGuestSteam);
	if (default.bGuestSteam)
	{
		class'CoopSteamJoin'.static.GuestSendSteamId(Slot);
	}
	class'CoopGuestLogLink'.static.Joined(default.GuestHost $ ":" $ default.GuestPort);
}

// Guest, a co-op Steam invite accepted (CoopSteamJoin): stop reconnecting to the old host and retrying a join; the
// invite's join connects anew (GuestConnect).
static function GuestStopTrying()
{
	if (default.bReconnecting || default.bJoinRetry)
	{
		`log("guest: a Steam invite came: stopped trying" @ default.GuestHost,, 'CoopLink');
	}
	default.bReconnecting = false;
	default.bJoinRetry = false;
}

// A join this game started that the host has not answered: its retry, its attempt, or the attempt the next tick forces
// (UIScreenListener_CoopPauseMenu.OnExitAnswer). False once the host gave the slot, and for the reconnect of a guest
// whose host left.
static function bool JoinUnderWay()
{
	return default.GuestHost != "" && !default.bReconnecting && (default.bJoinRetry || default.AttemptAt > 0 || default.bForcePending);
}

// The host this game joins or last joined, as the logs name it
static function string JoinTarget()
{
	return default.bGuestSteam ? "the host over Steam" : default.GuestHost $ ":" $ default.GuestPort;
}

// ---------------------------------------------------------------- timers (CoopLinkTimer)

// Every CoopLinkTimer.FAST_SECONDS: the short deadlines a player waits on. On the one-second Tick a deadline of N s took
// up to N + 1 s: the quiet leave's 1 s took 2 s in 167 of 277 leaves, the join's 3 s took 4.0 to 5.0 s, and a send's
// 0.5 s lead took up to 1.5 s (lab runs of 2026-12-06 and 07).
static function FastTick()
{
	if (default.LeaveAt > 0)
	{
		if (default.bLeaveHeld)
		{
			if (class'CoopMissionSummaryView'.static.IsUp())
			{
				return;
			}
			default.bLeaveHeld = false;
			class'CoopMissionLoading'.static.RestartClock("the player closed the mission summary");
			StartQuietLeave("mission map");
			return;
		}
		if (Now() >= default.LeaveAt)
		{
			FinishQuietLeave();
		}
		return;
	}
	// the world is paused for a map change from the Avenger (CoopDeparture): nothing new starts on this map
	if (class'CoopDeparture'.static.Pending())
	{
		return;
	}
	if (default.bJoinSendPending && Now() >= default.JoinSendAt)
	{
		default.bJoinSendPending = false;
		class'CoopTacticalNet'.static.HostSendCampaign();
	}
	class'CoopTacticalNet'.static.SendAnnounced();
	if (default.bReopenAfterReturn && Now() >= default.ReopenAt)
	{
		default.bReopenAfterReturn = false;
		default.bCampaignSent = false;
		default.bCampaignWait = true;
		HostOpen(default.HostPort, default.bHostSteam);
		default.WaitUntil = Now() + default.WaitForGuestsSeconds;
		`log("host: back on the Avenger: server reopened; waiting for guests" @ SlotList(default.MissionSlots),, 'CoopLink');
	}
}

// Every second.
static function Tick()
{
	class'CoopTacticalNet'.static.KeepBase();
	class'CoopRole'.static.DropStrangers();
	class'CoopActivity'.static.Tick();
	class'CoopRoster'.static.Tick();
	class'CoopHeartbeat'.static.Tick();
	class'CoopGuestLogLink'.static.Tick();
	class'CoopSteamJoin'.static.HostTick();
	OpenHostDialog();
	class'CoopGeoWatch'.static.HostTick();
	if (class'CoopSession'.static.IsConnected())
	{
		class'CoopSquadView'.static.Init();
		class'CoopSquadEdit'.static.Init();
		class'CoopHistoryPacer'.static.Ensure();
	}
	class'CoopSquadView'.static.HostTick();
	class'CoopSquadEdit'.static.Tick();
	// the co-op layers on this map, once its presentation layer is ready (the screen listeners can come too early)
	if (class'CoopRole'.static.CoopActive())
	{
		class'CoopHUDScreen'.static.Ensure();
		class'CoopDebrief'.static.Tick();
	}
	class'CoopMissionLoading'.static.CheckLoadOverdue();
	class'CoopModCheck'.static.SendHeldAnswer();
	if (default.NoAnswerText != "" && ShowDialog("Co-op: no answer from the host", default.NoAnswerText))
	{
		`log("join: no answer dialog:" @ default.NoAnswerText,, 'CoopLink');
		default.NoAnswerText = "";
	}
	if (default.InviteRefusedText != "" && ShowDialog("Co-op: Steam invite", default.InviteRefusedText))
	{
		`log("join: invite refused dialog:" @ default.InviteRefusedText,, 'CoopLink');
		default.InviteRefusedText = "";
	}
	class'CoopLeaving'.static.Tick();
	if (default.LeaveAt > 0 || class'CoopDeparture'.static.Pending())
	{
		return;    // the quiet leave (FastTick), or the world is paused for a map change from the Avenger (CoopDeparture): nothing new starts on this map
	}
	class'CoopTacticalNet'.static.SendHeld();
	class'CoopTacticalNet'.static.SendHeldAck();
	class'CoopResync'.static.Tick();
	if (class'CoopTacticalNet'.default.bRelayPending)
	{
		class'CoopTacticalNet'.static.SendRelay();
	}
	if (class'CoopTacticalNet'.default.bHandoffResendPending)
	{
		class'CoopTacticalNet'.static.ResendHandoff();
	}
	class'CoopRole'.static.Tick();
	class'CoopDropWait'.static.Tick();
	class'CoopAutosaveMgr'.static.AvengerTick();
	if (default.LoadCloseAt > 0 && Now() >= default.LoadCloseAt)
	{
		CloseAfterKeptLoad();
	}
	if (default.LoadReopenAt > 0 && Now() >= default.LoadReopenAt)
	{
		ReopenAfterKeptLoad();
	}
	if (default.bCampaignWait && Now() > default.WaitUntil)
	{
		`log("host: stopped waiting for guests on the Avenger after" @ int(default.WaitForGuestsSeconds) @ "s",, 'CoopLink');
		default.bCampaignWait = false;
		if (class'CoopRole'.default.ConnectedSlots.Length > 0)
		{
			HostSendCampaignOnce();
		}
	}
	// A guest inside a mission keeps its client net driver when the host closes (on the Avenger the engine
	// shuts it down and returns to the main menu): HasClientConnection() stayed true, so it never tried to
	// reconnect (run missionend-20261112-173212). Tear it down here, outside the network callback.
	if (default.bTearDownPending)
	{
		default.bTearDownPending = false;
		if (`XCOMNETMANAGER.HasClientConnection())
		{
			`XCOMNETMANAGER.Disconnect();
			`XCOMNETMANAGER.ResetConnectionData();
			`log("guest: dropped the dead connection to the host",, 'CoopLink');
		}
		// Leave the mission map before the next history arrives: a guest that reconnected on the mission map
		// and received the campaign there crashed ("GettingNameData", run missionend-20261112-174209). From
		// the main menu it reconnects and enters the Avenger or the next mission like any joining guest.
		if (class'CoopSession'.static.InTactical())
		{
			StartQuietLeave("mission map");
		}
		// on the Avenger, CoopHeadquartersController skipped the game's own way out
		else if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) != none)
		{
			StartQuietLeave("Avenger");
		}
		return;
	}
	if (default.bForcePending)
	{
		default.bForcePending = false;
		`XCOMNETMANAGER.ForceConnectionAttempt();
		return;
	}
	// The engine's handshake stops for good when the packet with the host's first answer to an attempt is lost. The
	// host starts each later packet with the connection's key, and this game drops every packet with a key until that
	// answer has come; the host drops this game's packets, which carry no key. Neither side times out, as each keeps
	// receiving packets (run 20261208-031943-test_shared_link_loss[AB5]: 5% loss, no join in 180 s, the attempt ran
	// until the join's give-up). A new attempt gets a new handshake.
	if (default.AttemptAt > 0 && class'CoopDropWait'.static.Since(default.AttemptAt) >= default.ConnectAnswerSeconds)
	{
		default.AttemptAt = 0;
		if (`XCOMNETMANAGER.HasClientConnection())
		{
			`log("guest: the host did not answer the connection attempt in" @ int(default.ConnectAnswerSeconds) @ "s: a new attempt",, 'CoopLink');
			`XCOMNETMANAGER.Disconnect();
			`XCOMNETMANAGER.ResetConnectionData();
			TryConnect();
			return;
		}
	}
	if (default.bReconnecting && !`XCOMNETMANAGER.HasClientConnection()
		&& int(Now()) % Max(1, int(default.ReconnectInterval)) == 0)
	{
		TryConnect();
	}
	// A guest that rejoined on the main menu seconds before the host closed the connection to build a mission got
	// its slot, never saw the close, and sat there "connected" without a history until the host quit (chosenassault
	// 2026-11-16: slot at 188 s, the host's close at 193 s, the guest's connection stayed up for 190 s). With no
	// history within JoinNoHistorySeconds of the slot, treat the host as lost and reconnect. The time the host
	// announced its game blocked (a movie, CoopHeartbeat) does not count.
	if (default.JoinedAt > 0 && class'CoopHeartbeat'.static.Busy(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
	{
		default.JoinedAt = Now();
	}
	if (default.JoinedAt > 0 && !default.bHistorySinceJoin && !default.bReconnecting && class'CoopRole'.static.IsGuest()
		&& !class'CoopSession'.static.InTactical() && `XCOMNETMANAGER.HasClientConnection()
		&& Now() - default.JoinedAt > default.JoinNoHistorySeconds)
	{
		`log("guest: no history" @ int(Now() - default.JoinedAt) @ "s since the slot or the last history batch: reconnecting",, 'CoopLink');
		DropHost(class'CoopMissionLoading'.const.LEFT_HERE,
			class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) @ "did not send the campaign");
		return;
	}
	// the deadline counts with an attempt under way too: an attempt at an address nobody answers stays open for the
	// engine's InitialConnectTimeout (360 s) before it fails
	if (default.bJoinRetry && !default.bReconnecting)
	{
		if (class'CoopDropWait'.static.Since(int(default.JoinRetryUntil)) > 0)
		{
			`log("guest: gave up joining" @ default.GuestHost $ ":" $ default.GuestPort @ "after" @ int(default.JoinRetrySeconds) @ "s",, 'CoopLink');
			default.NoAnswerText = default.bGuestSteam
				? "The host did not answer over Steam in" @ class'CoopDropWait'.static.MinSec(int(default.JoinRetrySeconds))
					$ ". Join again once the host is online."
				: "The host at" @ default.GuestHost $ ":" $ default.GuestPort @ "did not answer in"
					@ class'CoopDropWait'.static.MinSec(int(default.JoinRetrySeconds))
					$ ". Check the address, the port forward, or Tailscale, then join again.";
			GuestStop("no answer from the host");
		}
		else if (!`XCOMNETMANAGER.HasClientConnection() && int(Now()) % Max(1, int(default.ReconnectInterval)) == 0)
		{
			`log("guest: the host did not answer yet; trying again",, 'CoopLink');
			TryConnect();
		}
	}
	GuestWaitTick();
}

// Host, every second (Tick): the wait for the guests of a mission's build ends after WaitForGuestsSeconds, or at once
// with Start without them (CoopDropWait.StartWithoutAll). The mission goes out to the guests connected then. It ends
// no guest's wait: the soldiers of a guest not back yet still wait for it, with no time limit (CoopDropWait).
static function GuestWaitTick()
{
	if (default.bMissionRunning && !default.bMissionHistorySent && default.MissionSlots.Length > 0 && Now() > default.WaitUntil)
	{
		`log("host: stopped waiting for guests after" @ class'CoopDropWait'.static.GuestWaitEnd(),, 'CoopLink');
		if (class'CoopRole'.default.ConnectedSlots.Length > 0)
		{
			HostSendMissionOnce();
		}
		else
		{
			default.bMissionHistorySent = true;    // nobody came back: the host plays on; later joiners get the history
		}
	}
}

// The game's PvP code queues an "Opponent left - connection to the session has been lost" notice whenever a
// multiplayer connection drops, and shows it at the next chance (seen on the guest's screen during its own
// turn, run mission-20261113-085645: queued when the host closed the connection to build the mission). In co-op
// those drops are planned and the guest reconnects by itself, so the notice is dropped from the queue, and
// closed if it is already up. Runs every second once this game has hosted or joined.
static function SweepNotices()
{
	local XComOnlineEventMgr EventMgr;
	local XComPresentationLayerBase Pres;
	local TDialogueBoxData Data;

	EventMgr = `ONLINEEVENTMGR;
	if (EventMgr == none)
	{
		return;
	}
	EventMgr.RemoveAllSystemMessagesOfType(SystemMessage_QuitReasonOpponentDisconnected);
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.Get2DMovie() == none || Pres.Get2DMovie().DialogBox == none
		|| !Pres.Get2DMovie().DialogBox.GetTopDialogBoxData(Data))
	{
		return;
	}
	if (UICallbackData_SystemMessage(Data.xUserData) != none
		&& Data.strTitle == EventMgr.GetSystemMessageTitle(SystemMessage_QuitReasonOpponentDisconnected))
	{
		Pres.Get2DMovie().DialogBox.RemoveDialog();
		`log("closed the game's \"opponent left\" notice (co-op reconnects by itself)",, 'CoopLink');
	}
}

static function bool NeedsTimer()
{
	// once this game has hosted or joined: SweepNotices
	return default.LeaveAt > 0 || default.GuestHost != "" || default.HostPort > 0 || default.bJoinSendPending || class'CoopTacticalNet'.default.bRelayPending || class'CoopRole'.default.RollToken > 0 || default.bReconnecting || default.bForcePending || default.bTearDownPending || default.bReopenAfterReturn || default.bCampaignWait || (default.bMissionRunning && !default.bMissionHistorySent && default.MissionSlots.Length > 0)
		|| default.NoAnswerText != "" || default.InviteRefusedText != "" || class'CoopDropWait'.static.AnyAwaited();
}

// A dialog with OK, once the map is up and settled; false until then. A failed join's attempt can reload the main menu,
// and a dialog raised before that reload is gone with it.
static function bool ShowDialog(string Title, string Text)
{
	local XComPresentationLayerBase Pres;
	local TDialogueBoxData Data;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited || !Pres.IsPresentationLayerReady()
		|| !class'CoopMissionLoading'.static.MapSettled())
	{
		return false;
	}
	Data.eType = eDialog_Warning;
	Data.strTitle = Title;
	Data.strText = Text;
	Data.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
	Pres.UIRaiseDialog(Data);
	return true;
}

static function string SlotList(array<int> Slots)
{
	local string S;
	local int Slot;

	foreach Slots(Slot)
	{
		S $= (S == "" ? "" : ",") $ Slot;
	}
	return "[" $ S $ "]";
}
