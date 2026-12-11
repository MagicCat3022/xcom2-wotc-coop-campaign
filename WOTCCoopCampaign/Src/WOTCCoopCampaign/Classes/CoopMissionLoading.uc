//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionLoading.uc
//  PURPOSE: Guest side of a mission launch, as something the player can see. When the host launches a mission it
//           closes the connection while the mission is built (CoopLink explains why), the guest leaves the Avenger
//           for the main menu, reconnects and loads the mission from there: half a minute to a few minutes. From
//           the host's "CoopMissionBuilding" until the mission map shows (CoopTacticalRuleset ends the game's load),
//           the game's own pictures cover the trip, as they cover the host's (Briefs): on the Avenger and the main
//           menu the game's drop-ship briefing with the host's mission (CoopBriefingStart) over CoopLoadingScreen's
//           black backdrop, which carries the step the guest is at; the game's loading movie during each map change;
//           on the mission map, once the game stops that movie, black with the game's load animation until the map
//           shows (ShowBlackMap). The way back shows the game's return-flight screen with the host's result and
//           statistics (CoopBriefingEnd, CoopMissionReport) from the close of the mission summary to the Avenger's
//           load. The game's load animation shows on every map of these trips. When the host
//           leaves without such a launch (it went to the main menu, loads a save, quit its game or crashed, or the
//           network dropped), CoopLoadingScreen tells the guest how it lost the host while it reconnects
//           (BeginHostLeft, LEFT_*), naming the host and what the guest can do. A
//           guest that joins from the main menu gets that screen from the moment it confirms the host
//           (BeginConnect) until the Avenger loads or, in a running mission, until the mission map shows, with how
//           much of the campaign has arrived. A join, a wait for a host that left, and a launch or a return after
//           STOP_SECONDS or with a host that stopped answering have a button that stops it (CoopLink.GuestStop), as has
//           a trip to the mission map that failed (TripFailed), from that moment. The state lives in class defaults,
//           which survive the map changes. A plain Object.
//---------------------------------------------------------------------------------------
class CoopMissionLoading extends Object config(CoopCampaign);

const STEP_BUILDING = 1;   // the host builds the mission; the guest waits and reconnects
const STEP_JOINING = 2;    // the host took the guest back; the mission's data is on its way
const STEP_LOADING = 3;    // the guest loads the mission map
const GIVE_UP_SECONDS = 1200;
const NO_ANSWER_SECONDS = 20;    // a join's connection attempt this long without an answer: the screen says what to check
const STOP_SECONDS = 120;        // a launch or a return this long: the screen offers Stop waiting (a host that crashed)
const TRIP_SECONDS = 3;          // the map a trip to the mission map left from still ticks this long: the trip failed
const HOLD_SECONDS = 2.0;        // the mission map's load waits at most this long for this screen before it stops its loading movie
// how the guest lost its host (BeginHostLeft)
const LEFT_CLOSED = 0;    // the connection closed without a word from the host: its game closed or crashed
const LEFT_MENU = 1;      // the host said it went to the main menu (CoopLeaving.KIND_MENU)
const LEFT_LOAD = 2;      // the host said it loads a save (CoopLeaving.KIND_LOAD)
const LEFT_SILENT = 3;    // no beat from the host for SilenceSeconds: its game froze or crashed, or the network dropped
const LEFT_HERE = 4;      // this game left a host that is still there (CoopLink.DropHost): it froze, its sends were lost, or no history came
const LEFT_REJOIN = 5;    // the player chose to rejoin a host that is still there (CoopResync.RejoinAnswer)

var config bool bActive;
var config bool bReturn;    // the way back to the Avenger after a mission ("CoopMissionReturning"), not a launch
var config bool bHostLeft;  // the host left without a launch or a return (CoopLink.GuestLostHost)
var config int LeftHow;     // how this game lost the host (LEFT_*)
var config string LeftReason;   // how this game lost the host, naming it: the screen's line under its title (LeftText)
var config bool bJoin;      // a guest on the main menu joined and receives the campaign (BeginJoin)
var config int Step;
var config int StartedAt;   // seconds of the day (wall clock: map changes reset the game's own clocks)
var config int AckedAt;     // the guest acknowledged the mission history (clock seconds; 0 = not yet)
var config string TripMap;  // the mission map this guest travels to (TripStarted); "" = no trip under way
var config float TripAt;    // WorldInfo.RealTimeSeconds of the map the trip left from, when it left
var config string TripFailure;  // why the trip to the mission map failed (TripFailed); "" = it did not
var config bool bLoadingTestShots;
var config bool bPushing;          // runtime: Show is pushing the overlay   // test hook: CoopLoadingScreen takes a screenshot on each step and map
var config bool bTestClock;        // test hook: ClockSeconds reports TestClock
var config int TestClock;          // test hook: the seconds of the day ClockSeconds reports while bTestClock is set
var config string TestMissionName;   // test hook (@gallerymission): the operation a launch's briefing shows in place of the host's
var config string BriefOp;          // the launch's mission for its drop-ship briefing (CoopBriefingStart), from the host's
var config string BriefLocation;    // "CoopMissionBuilding" (ReadBriefing): its operation, its place, its mission
var config name BriefMission;       // template and its quest item's template ('' = none)
var config name BriefQuestItem;
var config float BlackAt;           // the launch's mission map: WorldInfo.RealTimeSeconds when its loading movie stopped (0 = not yet)
var config float AnimWaitAt;        // the launch's mission map: WorldInfo.RealTimeSeconds when its load began to wait for the
                                    // load animation (HoldLoadingMovie; 0 = not yet, -1 = the wait is over)
var config string LoadAnimMap;      // the map this game showed the game's load animation on for a trip ("" = none)

// Seconds of the day, 1 to 86399: midnight reads 1, so 0 is free for "never" in every timestamp field and
// CoopDropWait.Since reads 0 as a time that never happened.
static function int ClockSeconds()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec, Seconds;

	if (default.bTestClock)
	{
		Seconds = default.TestClock;
	}
	else
	{
		class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
		Seconds = Hour * 3600 + Min * 60 + Sec;
	}
	return Max(1, Seconds);
}

static function int ElapsedSeconds()
{
	local int Seconds;

	Seconds = ClockSeconds() - default.StartedAt;
	return Seconds < 0 ? Seconds + 86400 : Seconds;    // past midnight
}

// Guest: the host announced the launch ("CoopMissionBuilding": the mission's name and its turn mode).
static function Begin(string Name, optional bool bBackToAvenger, optional string TurnMode)
{
	if (!class'CoopRole'.static.IsGuest())
	{
		return;
	}
	default.bActive = true;
	default.bReturn = bBackToAvenger;
	default.bHostLeft = false;
	default.bJoin = false;
	if (!bBackToAvenger && default.TestMissionName != "")
	{
		// the gallery's fixed long name: the host's operation names are random
		default.BriefOp = default.TestMissionName;
	}
	default.Step = STEP_BUILDING;
	default.AckedAt = 0;
	default.BlackAt = 0;
	default.AnimWaitAt = 0;
	default.StartedAt = ClockSeconds();
	if (bBackToAvenger)
	{
		`log("mission loading: begin (back to the Avenger)",, 'CoopLoading');
	}
	else
	{
		`log("mission loading: begin" @ (Name == "" ? "(no name)" : Name),, 'CoopLoading');
		`log("mission loading: turn mode" @ (TurnMode == "" ? "(not sent)" : TurnMode),, 'CoopLoading');
	}
	Show();
}

// The way back starts only now (CoopLink.FastTick: the guest read the mission summary on the mission map, which can
// take minutes): the trip's waits (STOP_SECONDS, GIVE_UP_SECONDS) count from here.
static function RestartClock(string Why)
{
	default.StartedAt = ClockSeconds();
	`log("mission loading: the trip's clock starts again (" $ Why $ ")",, 'CoopLoading');
}

// CoopLink.GuestLostHost: the connection closed with no launch or return announced. The guest reconnects by itself
// (no time limit: until it connects or its player presses Stop waiting); the host comes back once it loads a save or
// hosts again. How: how this game lost the host (LEFT_*); Reason: why, for LEFT_SILENT, LEFT_HERE and LEFT_REJOIN
// (CoopLink.DropHost).
static function BeginHostLeft(int How, optional string Reason)
{
	if (!class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	default.bActive = true;
	default.bReturn = false;
	default.bHostLeft = true;
	default.LeftHow = How;
	default.LeftReason = LeftText(How, Reason);
	default.bJoin = false;
	default.Step = STEP_BUILDING;
	default.AckedAt = 0;
	default.StartedAt = ClockSeconds();
	`log("mission loading: begin (the host left):" @ default.LeftReason $ ";" @ Hint(),, 'CoopLoading');
	Show();
}

// CoopLink.GuestLostHost, MissionMapShown: the screen is in its first step, where this game has no connection to the
// host by plan: the host closed it to build the mission or for the way back, or this game has not been taken back yet
// (a wait for a host that left, a join's first attempts). From STEP_JOINING on the host has taken this game back
// (CoopLink.GuestJoined), and a close is the host leaving.
static function bool WaitsForConnection()
{
	return default.bActive && default.Step == STEP_BUILDING;
}

// The line under the "host left" screen's title, and the status line's (CoopStatusLine.HostLeftLine): how this game
// lost the host, naming it, in the player's words. The log keeps the cause (CoopHeartbeat, CoopLink.DropHost).
static function string LeftText(int How, string Reason)
{
	local string HostName;

	HostName = class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	switch (How)
	{
	case LEFT_MENU:
		return HostName @ "went to the main menu";
	case LEFT_LOAD:
		return HostName @ "is loading a save";
	case LEFT_CLOSED:
		return HostName @ "left the campaign";
	}
	return Reason;
}

// CoopLink.GuestConnect on the main menu: the player confirmed a host. The screen shows the connection attempt until
// the host answers with a slot (CoopLink.GuestJoined: STEP_JOINING).
static function BeginConnect(string Target)
{
	if (default.bActive || XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	default.bActive = true;
	default.bReturn = false;
	default.bHostLeft = false;
	default.bJoin = true;
	default.Step = STEP_BUILDING;
	default.AckedAt = 0;
	default.StartedAt = ClockSeconds();
	`log("mission loading: begin (connecting to" @ Target $ ")",, 'CoopLoading');
	Show();
}

// CoopLink.GuestJoined: a guest on the main menu got its slot and the campaign is on its way, with no screen up (a
// join that reconnects after its connection closed). The main menu's own status line (CoopStatusPanel) is no help
// here: the menu's Flash clip stays hidden for the menu's first seconds (a guest that joins then sees only the
// background), and once shown the line runs into the menu's buttons, which stay clickable.
static function BeginJoin()
{
	if (default.bActive || XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	default.bActive = true;
	default.bReturn = false;
	default.bHostLeft = false;
	default.bJoin = true;
	default.Step = STEP_JOINING;
	default.AckedAt = 0;
	default.StartedAt = ClockSeconds();
	`log("mission loading: begin (joining the host's campaign)",, 'CoopLoading');
	Show();
}

// Test hook (@loadtest): the screen on this map without a launch, on any machine.
static function TestBegin()
{
	default.bActive = true;
	default.bReturn = false;
	default.bHostLeft = false;
	default.bJoin = false;
	default.BriefOp = "Operation Test";
	default.BriefLocation = "Loading Screen";
	default.BriefMission = '';
	default.BriefQuestItem = '';
	default.Step = STEP_BUILDING;
	default.StartedAt = ClockSeconds();
	`log("mission loading: test begin on" @ class'WorldInfo'.static.GetWorldInfo().GetMapName(),, 'CoopLoading');
	Show();
}

// CoopLink.Tick: the mission history arrived and was acknowledged, but the host's "load the map" did not follow.
static function CheckLoadOverdue()
{
	local int Waited;

	if (!default.bActive || default.bReturn || default.AckedAt == 0 || class'CoopSession'.static.InTactical())
	{
		return;
	}
	Waited = ClockSeconds() - default.AckedAt;
	if (Waited < 0)
	{
		Waited += 86400;
	}
	if (Waited >= 20)
	{
		default.AckedAt = 0;
		`log("mission loading: no load command" @ Waited @ "s after the mission arrived: loading it",, 'CoopLoading');
		class'CoopTacticalNet'.static.LoadMissionAsWatcher();
	}
}

static function bool MapSettled()
{
	return !class'XComEngine'.static.IsLoadingMoviePlaying() && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds >= 3;
}

static function Advance(int NewStep, string Why)
{
	if (!default.bActive || NewStep <= default.Step)
	{
		return;
	}
	default.Step = NewStep;
	`log("mission loading: step" @ NewStep @ "(" $ Why $ ") after" @ ElapsedSeconds() @ "s",, 'CoopLoading');
}

static function End(string Why)
{
	local CoopLoadingScreen Overlay;
	local WorldInfo World;

	if (!default.bActive)
	{
		return;
	}
	World = class'WorldInfo'.static.GetWorldInfo();
	default.bActive = false;
	default.bHostLeft = false;
	default.bJoin = false;
	default.TripMap = "";
	default.TripFailure = "";
	`log("mission loading: end (" $ Why $ ") after" @ ElapsedSeconds() @ "s",, 'CoopLoading');
	HideBriefing("the trip is over");
	// now, not at the overlay's next refresh: a dialog can open in the same moment (a refused join, no answer)
	foreach World.AllActors(class'CoopLoadingScreen', Overlay)
	{
		Overlay.Refresh();
	}
}

// CoopTacticalRuleset, at the end of the mission map's load: the map shows. A launch's black seconds under the load
// animation (ShowBlackMap) end here, and the screen ends unless it waits for the host (WaitsForConnection). The host
// can leave in the load's last seconds (X2TacticalGameRuleset.LoadTacticalGame keeps the map black for 4 s after its
// loading movie): the screen then says how the host left (BeginHostLeft), and it stays up while this game leaves the
// map for the main menu (CoopLink.Tick), where it offers Stop waiting until the guest rejoins.
static function MissionMapShown()
{
	if (default.BlackAt > 0)
	{
		`log("mission loading: the mission map was black under the load animation for"
			@ int((class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - default.BlackAt) * 1000) @ "ms",, 'CoopLoading');
		default.BlackAt = 0;
	}
	if (WaitsForConnection())
	{
		`log("mission loading: the mission map shows; the screen stays: it waits for the host ("
			$ StepText(default.Step) $ ")",, 'CoopLoading');
		return;
	}
	End("the mission map shows");
}

// A launch or the way back: the game's own pictures show the trip, the drop-ship briefing (CoopBriefingStart,
// CoopBriefingEnd) over CoopLoadingScreen's black backdrop and the game's load animation, as on the host's trip. A
// join, a wait for a host that left and a trip to the mission map that failed (TripFailed) keep CoopLoadingScreen's
// box: the game has no screen that says those.
static function bool Briefs()
{
	return default.bActive && !default.bJoin && !default.bHostLeft && default.TripFailure == "";
}

// Host, "CoopMissionBuilding"'s parameters: the mission's name for the guests' loading screen, its turn mode, then
// what the drop-ship briefing shows (CoopBriefingStart), as UIDropShipBriefing_MissionStart.UpdateBriefingScreen reads
// it from the battle data: the operation, the place, the mission template and the quest item's template. A guest's
// history has no battle data before the mission map, and its XComHQ names no mission (the host's launch frame never
// reaches it: the connection closes first; spike Q1).
static function array<byte> LaunchParams(XComGameState_MissionSite MissionState, string TurnMode, optional name ActiveMission)
{
	local GeneratedMissionData Generated;

	if (MissionState == none)
	{
		return LaunchParamsFrom("", TurnMode, "", "", '', '');
	}
	Generated = MissionState.GeneratedMission;
	return LaunchParamsFrom(class'X2DownloadableContentInfo_WOTCCoopCampaign'.static.MissionLabel(MissionState), TurnMode,
		Generated.BattleOpName, MissionState.GetLocationDescription(), ActiveMission != '' ? ActiveMission : Generated.Mission.MissionName,
		Generated.MissionQuestItemTemplate);
}

static function array<byte> LaunchParamsFrom(string Label, string TurnMode, string Op, string Place, name Mission, name QuestItem)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Label, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(TurnMode, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Op, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Place, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Mission == '' ? "" : string(Mission), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(QuestItem == '' ? "" : string(QuestItem), Params);
	return Params;
}

// Guest, "CoopMissionBuilding" after the mission's name and its turn mode (CoopTacticalNet): the briefing's mission,
// empty from a host that sends none.
static function ReadBriefing(out array<byte> Params)
{
	local string Mission, QuestItem;

	default.BriefOp = Params.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params) : "";
	default.BriefLocation = Params.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params) : "";
	Mission = Params.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params) : "";
	QuestItem = Params.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params) : "";
	default.BriefMission = Mission == "" ? '' : name(Mission);
	default.BriefQuestItem = QuestItem == "" ? '' : name(QuestItem);
	`log("mission loading: the drop-ship briefing's mission: operation=" $ default.BriefOp @ "place=" $ default.BriefLocation
		@ "template=" $ default.BriefMission @ "quest item=" $ default.BriefQuestItem,, 'CoopLoading');
}

// CoopTacticalNet.LoadMissionAsWatcher: the command that loads the mission map Map went out. A map this game does not
// have fails with the main menu still up ("ERROR: The map 'Plot_X' does not exist." goes to the log, not to the
// command's answer: run 20261201-151703-test_mission_map_missing); a load the engine gives up on later falls back to
// another map. CheckTrip catches both.
static function TripStarted(string Map)
{
	default.TripMap = Map;
	default.TripAt = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	default.TripFailure = "";
}

// Show, every frame: the trip failed when this machine is on another map than the trip's, either the one it left from
// TRIP_SECONDS after the load command (the engine travels at its next tick) or a newer one (its clock started again).
// The trip ends on the first frame on its map: the guest can leave that map before its load ends (the host left, or
// went back to the Avenger), and the main menu it goes to then is no failed trip.
static function CheckTrip()
{
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (default.TripMap != "" && World.GetMapName() ~= default.TripMap)
	{
		default.TripMap = "";
		return;
	}
	if (!default.bActive || default.TripMap == "" || default.TripFailure != "" || class'CoopSession'.static.InTactical())
	{
		return;
	}
	if (World.RealTimeSeconds < default.TripAt)
	{
		TripFailed("the game loaded" @ World.GetMapName() @ "instead.");
	}
	else if (World.RealTimeSeconds - default.TripAt > TRIP_SECONDS)
	{
		TripFailed("the game stayed on" @ World.GetMapName() $ ".");
	}
}

// The trip to the mission map failed: the screen says why and offers its button at once.
static function TripFailed(string Why)
{
	local CoopLoadingScreen Overlay;

	default.TripMap = "";
	default.TripFailure = Why;
	// no mission map comes: the next tactical map this game loads (a retry, CheckLoadOverdue, or a mission of its
	// own) is no watcher's entry unless a load command says so again
	class'CoopTactical'.default.bEnterMissionWatching = false;
	`log("mission loading: the mission map did not load:" @ Why,, 'CoopLoading');
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopLoadingScreen', Overlay)
	{
		Overlay.Refresh();
	}
}

// The overlay on this map (CoopLinkTimer calls this every frame): loaded once per map into the modal movie, or the 2D
// movie without one, as CoopHUDScreen is, not pushed on the screen stack. Pushed on the stack it never showed in
// the screenshots (loadshow 2026-11-18: neither on the Avenger nor on the main menu, while CoopHUDScreen, loaded
// this way, did), and a screen of ours on the stack kept a mission map's loading screen up for minutes. It loads
// while the map's loading movie still plays, so it is up in the movie's last frame. On a mission map only in the
// last step (a launch, a join of a running mission, or a wait for a host that left and loaded a mission), and as soon
// as the map's UI is built (X2Action_InitUI in the start state's visuals), while the load still runs: once the load's
// work is done the game stops its loading movie and keeps the map black for 4 s
// (X2TacticalGameRuleset.LoadTacticalGame), which the overlay covers. Loaded only at the load's end
// (IsPresentationLayerReady), it came in the frame the game asked the movie to stop, and its Flash clip had only the
// movie's last 0.12 to 0.76 s to come up: in run 20261207-131700-test_mission-hduwi0zl the movie ended 0.15 s after
// that frame and the map showed black for 0.05 s before the overlay drew. Under the movie the overlay sends its
// panels to Flash each frame (CoopLoadingScreen.SendUnderMovie), and the load waits for it before it stops the movie
// (HoldLoadingMovie). A launch shows no overlay there: the game's load animation (ShowBlackMap), which the load waits
// for the same way.
static function Show()
{
	local XComPlayerController PC;
	local XComPresentationLayerBase Pres;
	local CoopLoadingScreen Overlay;
	local UIMovie Movie;
	local bool bMissionMap;

	CheckTrip();
	bMissionMap = class'CoopSession'.static.InTactical();
	if (!default.bActive || (bMissionMap && default.Step != STEP_LOADING && !LeavesMissionMap()))
	{
		return;
	}
	if (ElapsedSeconds() > GIVE_UP_SECONDS)
	{
		End("gave up after" @ GIVE_UP_SECONDS @ "s");
		return;
	}
	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Pres = PC != none ? PC.Pres : none;
	// not before the presentation layer is ready: a screen loaded earlier never shows (the game's own red screens
	// wait for this too, XComPresentationLayerBase.UIRedScreen)
	if (Pres == none || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited
		|| !OverlayMayLoad(bMissionMap, Pres.m_bPresLayerReady, Pres.IsPresentationLayerReady()))
	{
		return;
	}
	if (Briefs() && bMissionMap && !default.bReturn)
	{
		ShowBlackMap(Pres);
		return;
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopLoadingScreen', Overlay)
	{
		break;
	}
	if (Overlay != none)
	{
		Overlay.SendUnderMovie();
	}
	else
	{
		// the modal movie (the game's system dialogs; drawn above the rest) when there is one: on the main menu a guest
		// returns to after leaving the Avenger the overlay never showed in the 2D movie (loadshow 2026-11-19)
		Movie = Pres.GetModalMovie();
		if (Movie == none || !Movie.bIsInited)
		{
			Movie = Pres.Get2DMovie();
		}
		Overlay = Pres.Spawn(class'CoopLoadingScreen', Pres);
		Overlay.InitScreen(XComPlayerController(Pres.Owner), Movie);
		Movie.LoadScreen(Overlay);
		`log("mission loading: overlay shown on" @ class'WorldInfo'.static.GetWorldInfo().GetMapName() @ "step" @ default.Step
			@ (Movie == Pres.Get2DMovie() ? "(2D movie)" : "(modal movie)"),, 'CoopLoading');
	}
	if (Briefs())
	{
		ShowBriefing(Pres, Overlay);
	}
	else if (default.LoadAnimMap != "")
	{
		HideBriefing("the trip has no briefing now (a join, the host left, or the trip failed)");
	}
}

// The way back on the mission map: the guest's player closed the mission summary and the quiet leave for the main
// menu is under way (CoopLink.StartQuietLeave), so the return flight's screen shows from here, as the game's own
// follows its summary.
static function bool LeavesMissionMap()
{
	return default.bReturn && class'CoopLink'.default.LeaveAt > 0 && !class'CoopLink'.default.bLeaveHeld;
}

// Show, a launch or the way back: the trip's drop-ship briefing, loaded into the overlay's movie after the overlay so
// that it draws above the overlay's black backdrop, and the game's load animation above both. The game draws the
// briefing on the drop-ship's monitor at 172 %, which fills the screen (spike Q1).
static function ShowBriefing(XComPresentationLayerBase Pres, CoopLoadingScreen Overlay)
{
	local class<UIScreen> Want;

	Want = default.bReturn ? class<UIScreen>(class'CoopBriefingEnd') : class<UIScreen>(class'CoopBriefingStart');
	if (Overlay.Briefing != none && Overlay.Briefing.Class != Want)
	{
		HideBriefing("the trip changed");
	}
	if (Overlay.Briefing == none)
	{
		Overlay.Briefing = Pres.Spawn(Want, Pres);
		Overlay.Briefing.InitScreen(XComPlayerController(Pres.Owner), Overlay.Movie);
		Overlay.Movie.LoadScreen(Overlay.Briefing);
		`log("mission loading: drop-ship briefing" @ Want.Name @ "shown on" @ class'WorldInfo'.static.GetWorldInfo().GetMapName()
			@ "step" @ default.Step,, 'CoopLoading');
	}
	ShowLoadAnimation(Pres);
}

// The trip's briefing goes (Why), and the load animation the trip showed on this map with it. Nothing to do when
// neither came since the last call (LoadAnimMap comes with each).
static function HideBriefing(string Why)
{
	local CoopLoadingScreen Overlay;
	local XComPlayerController PC;
	local WorldInfo World;

	if (default.LoadAnimMap == "")
	{
		return;
	}
	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.AllActors(class'CoopLoadingScreen', Overlay)
	{
		if (Overlay.Briefing != none)
		{
			`log("mission loading: drop-ship briefing" @ Overlay.Briefing.Class.Name @ "removed:" @ Why,, 'CoopLoading');
			Overlay.Movie.RemoveScreen(Overlay.Briefing);
			Overlay.Briefing = none;
		}
	}
	PC = XComPlayerController(World.GetALocalPlayerController());
	if (default.LoadAnimMap == World.GetMapName() && PC != none && PC.Pres != none)
	{
		PC.Pres.UILoadAnimation(false);
	}
	default.LoadAnimMap = "";
}

// The game's load animation (UILoadScreenAnimation, in the modal movie), as the game shows it over its own loads; it
// comes once per map (the presentation layer keeps it) and after this trip's screens on that map, so it draws above them
static function ShowLoadAnimation(XComPresentationLayerBase Pres)
{
	if (default.LoadAnimMap != class'WorldInfo'.static.GetWorldInfo().GetMapName())
	{
		default.LoadAnimMap = class'WorldInfo'.static.GetWorldInfo().GetMapName();
		`log("mission loading: the game's load animation shows on" @ default.LoadAnimMap,, 'CoopLoading');
	}
	Pres.UILoadAnimation(true);
}

// Show, the launch's mission map once its UI is built: the game's loading movie covers the map's build, and once the
// game stops it (the visuals' HideLoadingScreen, or the load's begin block for a guest's load) the map stays black
// until the load ends (X2TacticalGameRuleset.LoadTacticalGame keeps the camera faded about 4 s). The game's load
// animation shows over that black, as over the game's own loads; MissionMapShown logs its length (spike Q4: 3 to 5 s).
static function ShowBlackMap(XComPresentationLayerBase Pres)
{
	if (default.BlackAt <= 0 && !class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		default.BlackAt = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
		`log("mission loading: the loading movie stopped; the mission map is black under the load animation",, 'CoopLoading');
	}
	ShowLoadAnimation(Pres);
}

// Whether the overlay may load now: on a mission map (bMissionMap) once its UI is built (bUIBuilt, the presentation
// layer's own flag: X2Action_InitUI), though the load still runs; elsewhere once the presentation layer is ready
// (bLayerReady, which on a mission map waits for the load's end as well).
static function bool OverlayMayLoad(bool bMissionMap, bool bUIBuilt, bool bLayerReady)
{
	return bMissionMap ? bUIBuilt : bLayerReady;
}

// CoopTacticalRuleset, in the mission map's load: true while the load waits before it stops its loading movie, so
// that the overlay (a launch: the game's load animation) is up in the movie's last frame and covers the map's black
// seconds from the first frame after it. It loads the overlay if this frame's CoopLinkTimer has not yet. Logs once per
// map when the wait ends.
static function bool HoldLoadingMovie()
{
	local CoopLoadingScreen Overlay;
	local bool bHold;
	local int Down;
	local string DownNames;
	local float Now;

	if (!default.bActive || default.Step != STEP_LOADING || !class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		return false;
	}
	Show();
	if (Briefs() && !default.bReturn)
	{
		return HoldForLoadAnimation();
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopLoadingScreen', Overlay)
	{
		break;
	}
	if (Overlay == none || Overlay.bMovieHeld)
	{
		return false;    // nothing to wait for: the overlay cannot load here, or this load's wait is over
	}
	Now = Overlay.WorldInfo.RealTimeSeconds;
	if (Overlay.HeldAt <= 0)
	{
		Overlay.HeldAt = Now;
	}
	Down = Overlay.PanelsDown(DownNames);
	bHold = HoldsLoadingMovie(true, Down == 0, Now - Overlay.HeldAt);
	if (!bHold)
	{
		Overlay.bMovieHeld = true;
		if (Down == 0)
		{
			`log("mission loading: the loading screen is up under the loading movie" @ int((Now - Overlay.LoadedAt) * 1000)
				@ "ms after it loaded (the load waited" @ int((Now - Overlay.HeldAt) * 1000) @ "ms for it); the load stops the movie",, 'CoopLoading');
		}
		else
		{
			`log("mission loading: the loading screen is not up after" @ int((Now - Overlay.HeldAt) * 1000) @ "ms under the loading movie:"
				@ Down @ "of" @ Overlay.ChildPanels.Length @ "panels not inited (" $ DownNames $ "); the load stops the movie without it",, 'CoopLoading');
		}
	}
	return bHold;
}

// HoldLoadingMovie on a launch's mission map: the load waits for the game's load animation (ShowBlackMap) to be up,
// from the frame it loads (the map's UI is built then).
static function bool HoldForLoadAnimation()
{
	local UILoadScreenAnimation Animation;
	local WorldInfo World;
	local bool bLoaded, bUp, bHold;
	local float Now;

	if (default.AnimWaitAt < 0)
	{
		return false;    // this load's wait is over
	}
	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.AllActors(class'UILoadScreenAnimation', Animation)
	{
		bLoaded = true;
		bUp = bUp || Animation.bIsInited;
	}
	if (!bLoaded)
	{
		return false;    // nothing to wait for: it cannot load yet
	}
	Now = World.RealTimeSeconds;
	if (default.AnimWaitAt == 0)
	{
		default.AnimWaitAt = Now;
	}
	bHold = HoldsLoadingMovie(true, bUp, Now - default.AnimWaitAt);
	if (!bHold)
	{
		`log("mission loading: the game's load animation is" @ (bUp ? "up" : "not up") @ "under the loading movie (the load waited"
			@ int((Now - default.AnimWaitAt) * 1000) @ "ms for it); the load stops the movie",, 'CoopLoading');
		default.AnimWaitAt = -1;
	}
	return bHold;
}

// The rule of HoldLoadingMovie: the load of the mission map in the last step waits while its loading movie plays and
// the overlay is not up yet (its Flash clip and every panel in it inited), for at most HOLD_SECONDS (SinceHeld: since
// the load began to wait).
static function bool HoldsLoadingMovie(bool bMoviePlaying, bool bScreenUp, float SinceHeld)
{
	return default.bActive && default.Step == STEP_LOADING && bMoviePlaying && !bScreenUp && SinceHeld < HOLD_SECONDS;
}

// The top screen, not counting mouse guards and the game's debug red screens (they come and go on their own).
static function UIScreen TopScreen(UIScreenStack Stack)
{
	local int i;

	for (i = 0; i < Stack.Screens.Length; i++)
	{
		if (Stack.Screens[i] != none && UIMouseGuard(Stack.Screens[i]) == none && UIRedScreen(Stack.Screens[i]) == none)
		{
			return Stack.Screens[i];
		}
	}
	return none;
}

// The host's name, as the guest's roster has it; "" before the host's first roster message (a join's first seconds).
static function string HostName()
{
	return (class'CoopRoster'.default.PlayerNames.Length > 0) ? class'CoopRoster'.default.PlayerNames[0] : "";
}

// The host's name in a sentence: "the host" only before the guest knows it.
static function string HostWords()
{
	return HostName() != "" ? HostName() : "the host";
}

// The title names the host, as the game's "Joining <PlayerName>" does; a launch or a return is the squad's own trip.
static function string Title()
{
	if (default.bJoin)
	{
		return HostName() != "" ? "JOINING" @ Caps(HostName()) $ "'S CAMPAIGN" : "JOINING A CAMPAIGN";
	}
	if (default.bHostLeft)
	{
		switch (default.LeftHow)
		{
		case LEFT_LOAD:
			return Caps(HostWords()) @ "IS LOADING A SAVE";
		case LEFT_SILENT:
		case LEFT_HERE:
			return "CONNECTION LOST";
		case LEFT_REJOIN:
			return "REJOINING" @ Caps(HostWords()) $ "'S CAMPAIGN";
		}
		return Caps(HostWords()) @ "LEFT";
	}
	return default.bReturn ? "RETURNING TO THE AVENGER" : "LAUNCHING MISSION";
}

// The line under the title: how the host left, or the operation of a launch whose trip failed (a launch shows the
// drop-ship briefing until then: Briefs). None on a join: the title names the host.
static function string Subtitle()
{
	if (default.bHostLeft)
	{
		return default.LeftReason;
	}
	return (default.bJoin || default.bReturn) ? "" : default.BriefOp;
}

// The line at the bottom: what happens next without the player, or after a failed trip to the mission map what the
// player can do.
static function string Hint()
{
	if (default.TripFailure != "")
	{
		return "Check that your DLC and mods match" @ HostWords() $ "'s, then join again.";
	}
	if (default.bJoin)
	{
		return class'CoopTactical'.default.bEnterMissionWatching
			? "You join the mission when it is ready." : "You join" @ HostWords() @ "on the Avenger.";
	}
	if (default.bHostLeft)
	{
		switch (default.LeftHow)
		{
		case LEFT_MENU:
			return "You rejoin when" @ HostWords() @ "loads the campaign.";
		case LEFT_LOAD:
			return "You rejoin once the save has loaded.";
		case LEFT_HERE:
			return "You rejoin" @ HostWords() $ "'s campaign.";
		case LEFT_REJOIN:
			return "You load" @ HostWords() $ "'s campaign.";
		}
		// a Steam host whose game restarted has a new Steam game server: the old one never answers again
		return "You rejoin when" @ HostWords() @ "is back in the campaign."
			$ (class'CoopLink'.default.bGuestSteam ? " If" @ HostWords() $ "'s game restarted, accept the new Steam invite." : "");
	}
	return default.bReturn ? "You join" @ HostWords() @ "on the Avenger." : "You join the mission when it is ready.";
}

// What the player can check while the wait is stuck: that the trip to the mission map failed (TripFailed; the map
// names are in the log), or for a join's connection attempt that has had no answer for NO_ANSWER_SECONDS, what to
// check for a join over Steam or at an address (CoopLink.bGuestSteam); "" otherwise.
static function string NoAnswerLine()
{
	return NoAnswerLineAt(ElapsedSeconds());
}

static function string NoAnswerLineAt(int Seconds)
{
	if (default.bActive && default.TripFailure != "")
	{
		return "The mission did not load.";
	}
	if (!default.bActive || !default.bJoin || default.Step != STEP_BUILDING || Seconds < NO_ANSWER_SECONDS)
	{
		return "";
	}
	return class'CoopLink'.default.bGuestSteam ? "No answer yet. Ask for a new invite." : "No answer yet. Check the address.";
}

// The screen's button: it stops a join, the wait for a host that left, a launch or a return that has taken
// STOP_SECONDS, one whose host stopped answering (CoopHeartbeat.Late: connected, its beats 6 s late with nothing
// announced), or one whose trip to the mission map failed (CoopLink.GuestStop); "" = no button. A slow PC loads a
// mission in well over a minute with its beats coming, so only silence brings the button before STOP_SECONDS. None on a
// mission map: the overlay is up there for the last seconds of the load, and a stop there leaves the guest in the
// mission without a connection.
static function string StopLabel()
{
	return class'CoopSession'.static.InTactical() ? ""
		: StopLabelAt(ElapsedSeconds(), class'CoopHeartbeat'.static.Late(class'XComGameState_CoopCampaign'.const.SLOT_HOST));
}

static function string StopLabelAt(int Seconds, optional bool bHostLate)
{
	if (default.bJoin)
	{
		return "Cancel";
	}
	return (default.bHostLeft || default.TripFailure != "" || bHostLate || Seconds >= STOP_SECONDS) ? "Stop waiting" : "";
}

// The three steps: the address a join connects to stays in the log, the amount of the campaign that has arrived fills
// the bar (CoopLoadingScreen).
static function string StepText(int Which)
{
	if (default.bJoin)
	{
		switch (Which)
		{
		case STEP_BUILDING:
			return "Contacting" @ HostWords();
		case STEP_JOINING:
			return "Loading the campaign";
		case STEP_LOADING:
			return (class'CoopTactical'.default.bEnterMissionWatching || default.TripFailure != "")
				? "Loading the mission" : "Loading the Avenger";
		}
		return "";
	}
	if (default.bHostLeft)
	{
		switch (Which)
		{
		case STEP_BUILDING:
			return "Rejoining" @ HostWords();
		case STEP_JOINING:
			return "Loading the campaign";
		case STEP_LOADING:
			return "Entering the campaign";
		}
		return "";
	}
	if (default.bReturn)
	{
		switch (Which)
		{
		case STEP_BUILDING:
			return HostSubject() @ "is loading the Avenger";
		case STEP_JOINING:
			return "Loading the campaign";
		case STEP_LOADING:
			return "Loading the Avenger";
		}
		return "";
	}
	switch (Which)
	{
	case STEP_BUILDING:
		return HostSubject() @ "is preparing the mission";
	case STEP_JOINING:
		return "Loading the mission";
	case STEP_LOADING:
		return "Loading the mission map";
	}
	return "";
}

// The host's name at the start of a sentence: "The host" only before the guest knows it.
static function string HostSubject()
{
	return HostName() != "" ? HostName() : "The host";
}
