//---------------------------------------------------------------------------------------
//  FILE:    CoopHarness.uc
//  PURPOSE: Test bot. Runs a scripted list of console commands from XComCoopHarness.ini
//           so automated tests can drive two game instances without a human.
//           Every step is logged with the 'CoopHarness' tag; the test runner reads
//           Launch.log to check results. Does nothing when Steps is empty.
//---------------------------------------------------------------------------------------
class CoopHarness extends Actor config(CoopHarness);

// Default time of the waits that every passing lab run met within 30 s (see StartWait). Every other wait keeps 180 s.
const SHORT_WAIT_SECONDS = 60;
// A wait looks at its state on the tick after its step, then every POLL_SECONDS.
const POLL_SECONDS = 0.25;
// The waits for a state that lasts a moment look this often. The turn banner's (@waitbanner): the banner shows for
// CoopTurnBannerPanel.BANNER_SECONDS (3 s), and a shot after the wait must come while it shows (guide run
// 20261207-063447-test_guide_campaign: a wait that looked once a second met it 0.95 s after the banner showed). A
// rejoined guest's watch of the host's turn (@waitwatching): it lasted 0.9 s, from the mission map's first frame to the
// host's end of turn (run 20261207-160154-test_deadbodies_rejoin-j_x0ey2b); the 11 runs before met it 0.05 to 2.0 s
// into watches of 0.85 to 5.6 s, one in the watch's last frame (20261207-050438-test_deadbodies_rejoin-0fxmuvh9).
const FAST_POLL_SECONDS = 0.1;
// The red screens' wait of @shot looks a second after the step closed them, and once a second after that: the screens
// they hid show again through Flash commands their movie runs at its next update (CoopContentTests @shot).
const SHOT_POLL_SECONDS = 1.0;
// @shot waits this long at most for the co-op HUD's next refresh (StartShot): twice its timer
const SHOT_HUD_SECONDS = 1.0;
// SwitchState: the join of the host a @connect named came (or no @connect waits), is under way, or is not under way
const SWITCH_DONE = 0;
const SWITCH_WAITS = 1;
const SWITCH_NONE = 2;

struct HarnessStep
{
	var float Delay;   // seconds to wait before running Cmd
	var string Cmd;    // console command, or a harness command starting with '@'
};

var config string InstanceTag;
var config array<HarnessStep> Steps;
// test runs: CoopCutsceneSkip skips movies and mission matinees on every map (coopkit sets it unless a scenario
// keeps its cutscenes)
var config bool bSkipCutscenes;
// test runs: CoopEndScreenSkip continues a guest's post-mission screens on every map (coopkit sets it unless a
// scenario keeps them)
var config bool bSkipEndScreens;
// test runs: the game's Zip Mode option on (SetZipMode; coopkit sets it unless a scenario keeps the normal speed)
var config bool bZipMode;

// config only so default.NextStep may be written: it carries progress across map loads (never saved)
var config int NextStep;
// wall clock (seconds of the day) when the pending step is due, 0 = none. A map load re-creates the harness and
// used to restart the step's whole delay: a guest reconnecting after its host quit reloads the main menu every
// ~64 s, so a 90 s step never came and the copy ran until the runner's timeout (relayleave, 2026-11-16).
var config float StepDueAt;
// @holdmark: 1 + the step that set the hold (0 = none), so that the step's run after a map load keeps that hold
var config int HoldMarkStep;

// Active wait started by @waitconn / @waithist and the other wait steps: looked at on the next tick (CheckWait), then
// every PollSeconds (PollWait).
var name WaitKind;
var int WaitArg;
var float WaitLeft;
var float PollSeconds;
var float PressLeft;   // @endturn, @passturns: seconds until the wait presses End Turn again
var string WaitText;   // @waitline, @waittoast; the target of the acting waits (@clickui, @pausekey, @lookat ...)
// The steps that act on a state an earlier step just started wait for that state, at most this long, and log why they
// gave up: a camera's arrival, the pause menu holding the focus, a button or row to click. With the 0.3 s step pause
// they acted before it (gate runs of 20261209: a shot during the camera's move, a key while a red screen held the focus)
const ACT_WAIT_SECONDS = 10;
// @startwithout: how long the step looks for the Start without button. A loaded co-op mission's launch wait showed it
// 0.01 s after the co-op HUD loaded (run 20261210-192334-gatecrasher-reload-started-x_lpeffl), and a mission no guest
// holds shows none.
const START_WITHOUT_SECONDS = 15;
var X2Camera_LookAtLocation LookCam;    // @lookat, @lookmarks, @lookevac: the look the step waits for (WaitCamera)

// @netwatch: queue logging
var float NetWatchLeft;
var string LastNetWatch;

// @save: the slot being written, and whether the game has written it
var int SaveSlot;
var bool bSaveWritten;

// config only so default.SavedFile may be written: the file of this process's last save the game wrote, for a
// @loadsaved after a map load (never saved)
var config string SavedFile;
var config array<string> SavedFiles;    // "@loadsaved N": the files this process saved, in order (never saved)
var config int HoldHudSeconds;    // @holdhud: the Avenger's next HUD comes this many seconds late (never saved)
// @connect: the host it named ("a.b.c.d:port"; "" = none) and the joins of this process until then
// (CoopHarnessNet.JoinCount), until a @waitstrategy or @waittactical has seen that host's join (never saved)
var config string ConnectTo;
var config int ConnectJoins;
// @newcampaign: its debug campaign's start has not ended yet (CheatStartRuns; never saved)
var config bool bCheatStartPending;

// @waitturn: the game had ended this copy's turn before the wait saw it; the @endturn after it ends nothing
var bool bTurnOver;

// @endturn: the initiative (group) whose turn this copy ended
var int EndTurnInitiative;

// index of the step running now
var int CurrentStep;

// a save load from the running Avenger waits for the world's pause (CoopDeparture): the save it loads then
var OnlineSaveGame PendingSave;

static function CoopHarness EnsureSpawned(Actor Spawner)
{
	local CoopHarness Harness;

	foreach Spawner.AllActors(class'CoopHarness', Harness)
	{
		return Harness;
	}
	return Spawner.Spawn(class'CoopHarness');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	class'CoopHarnessNet'.static.Init();
	class'CoopSession'.static.Init();
	class'CoopJoin'.static.Init();
	class'CoopSession'.static.HookHistory();
	NextStep = default.NextStep;
	`log("ready tag=" $ InstanceTag @ "steps=" $ Steps.Length @ "next=" $ NextStep @ "map=" $ WorldInfo.GetMapName()
		@ "historyFrames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopHarness');    // does a guest keep its history on the main menu?
	TestEvent("ready", JNum("step", NextStep) $ "," $ JStr("map", WorldInfo.GetMapName()));
	ScheduleNext(true);
	if (bSkipCutscenes && Steps.Length > 0)
	{
		class'CoopCutsceneSkip'.static.EnsureSpawned(self);
	}
	if (bSkipEndScreens && Steps.Length > 0)
	{
		class'CoopEndScreenSkip'.static.EnsureSpawned(self);
	}
	if (Steps.Length > 0)
	{
		SetZipMode();
	}
	class'CoopFilm'.static.Resume(self);
	class'CoopCoverWatch'.static.Resume(self);
	if (default.HoldHudSeconds > 0 && XComHeadquartersGame(WorldInfo.Game) != none)
	{
		SetTimer(0.25f, true, nameof(PollHoldHud));
	}
}

// The game's Zip Mode option (Options > Gameplay): faster unit animations and shorter action delays
// (X2Action.ShouldPlayZipMode reads the profile's bEnableZipMode at each action). Set on every map, both ways, so that
// neither a profile read after an earlier map nor a profile the copy saved in another run decides it.
function SetZipMode()
{
	local XComOnlineProfileSettings Profile;

	Profile = `XPROFILESETTINGS;
	if (Profile == none)
	{
		`log("zip mode: no profile settings yet on map=" $ WorldInfo.GetMapName(),, 'CoopHarness');
		return;
	}
	Profile.Data.bEnableZipMode = bZipMode;
	if (bZipMode)
	{
		`log("zip mode on, map=" $ WorldInfo.GetMapName(),, 'CoopHarness');
	}
	else
	{
		`log("zip mode off, map=" $ WorldInfo.GetMapName(),, 'CoopHarness');
	}
}

function float WallSeconds()
{
	local int Year, Month, DayOfWeek, Day, Hour, Minute, Second, MSec;

	GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Minute, Second, MSec);
	return Hour * 3600 + Minute * 60 + Second + MSec / 1000.0f;
}

// bResume: after a map load, keep the due time the step already had (only what is left of its delay)
function ScheduleNext(optional bool bResume)
{
	local float Delay;

	if (NextStep >= Steps.Length)
	{
		`log("done tag=" $ InstanceTag,, 'CoopHarness');
		TestEvent("done", JNum("steps", Steps.Length));
		return;
	}
	Delay = FMax(Steps[NextStep].Delay, 0.01f);
	if (bResume && default.StepDueAt > 0)
	{
		Delay = default.StepDueAt - WallSeconds();
		if (Delay < -43200)
		{
			Delay += 86400;    // past midnight
		}
		Delay = FClamp(Delay, 0.01f, FMax(Steps[NextStep].Delay, 0.01f));
		`log("step" @ NextStep @ "resumes after the map load in" @ Delay @ "s",, 'CoopHarness');
	}
	default.StepDueAt = WallSeconds() + Delay;
	SetTimer(Delay, false, nameof(RunNext));
}

// "@sendcmd CoopMissionEnd 2 0 0": sends the remote command with those int params, as a game with another slot would
function SendCmd(string Args)
{
	local array<string> Parts;
	local array<byte> Params;
	local int i;

	Parts = SplitString(Args, " ", true);
	for (i = 1; i < Parts.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(int(Parts[i]), Params);
	}
	`XCOMNETMANAGER.SendRemoteCommand(Parts[0], Params);
	`log("sendcmd" @ Args,, 'CoopHarness');
}

function RunNext()
{
	local string Cmd;

	Cmd = Steps[NextStep].Cmd;
	default.StepDueAt = 0;
	`log("step" @ NextStep @ "cmd=" $ Cmd,, 'CoopHarness');
	TestEvent("step", JNum("step", NextStep) $ "," $ JStr("cmd", Cmd));
	CurrentStep = NextStep;
	NextStep++;
	default.NextStep = NextStep;

	if (Left(Cmd, 1) == "@")
	{
		RunHarnessCommand(Mid(Cmd, 1));
	}
	else
	{
		GetALocalPlayerController().ConsoleCommand(Cmd);
	}
	if (WaitKind == '')
	{
		ScheduleNext();
	}
}

function StartWait(name Kind, int Arg)
{
	WaitKind = Kind;
	WaitArg = Arg;
	WaitLeft = (Kind == 'Prompt' || Kind == 'NoBaton' || Kind == 'LineGone' || Kind == 'Dialog' || Kind == 'ChatSend')
		? float(SHORT_WAIT_SECONDS) : 180.0f;
	// A map load ends this actor and its wait: the next map's harness runs this step again, so a wait is never
	// skipped (a guest whose connection times out during @waitfp reloads the main menu). Not for MapChange (its
	// callers choose the next map's step), PassTurns (it ends with the map: a transfer's next map is a mission map
	// too, where the steps after it play), EndTurn and Save (they follow a command that must not run twice).
	if (Kind != 'MapChange' && Kind != 'PassTurns' && Kind != 'EndTurn' && Kind != 'Save')
	{
		default.NextStep = CurrentStep;
	}
	PollSeconds = (Kind == 'Banner' || Kind == 'Watching' || Kind == 'ShotHud') ? FAST_POLL_SECONDS : (Kind == 'Shot' ? SHOT_POLL_SECONDS : POLL_SECONDS);
	PressLeft = 1.0f;
	SetTimer(PollSeconds, true, nameof(PollWait));
	if (Kind != 'Shot')
	{
		// on the next tick: the step that starts a wait sets its seconds and its text after this call
		SetTimer(0.001f, false, nameof(CheckWait));
	}
}

function bool IsMyXComTurn()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_AIGroup Group;

	if (!class'CoopSession'.static.InTactical())
	{
		return false;
	}
	Rules = `TACTICALRULES;
	if (!Rules.IsInState('TurnPhase_UnitActions'))
	{
		return false;
	}
	Group = XComGameState_AIGroup(`XCOMHISTORY.GetGameStateForObjectID(Rules.CachedUnitActionInitiativeRef.ObjectID));
	// an empty group (every soldier of that guest mind-controlled) is run, and skipped, by the host: not a turn
	return Group != none && Group.TeamName == eTeam_XCom && Group.m_arrMembers.Length > 0
		&& class'CoopTactical'.static.ControllerOfInitiative(Group) == class'CoopRole'.static.LocalSlot();
}

// The XCom turn (the XCom player's turn count) in which one of this copy's XCom groups last began its turn, from the
// history's group-begin frames (the other machines' turns arrive in their partial histories); with shared turns any
// XCom group's (every player acts in it). 0 = none since the start state.
static function int OwnGroupTurn()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameStateContext_TacticalGameRule Context;
	local XComGameState_AIGroup Group;
	local int i, StartIndex;

	History = `XCOMHISTORY;
	StartIndex = History.FindStartStateIndex();
	for (i = History.GetNumGameStates() - 1; i > StartIndex; --i)
	{
		Frame = History.GetGameStateFromHistory(i);
		Context = XComGameStateContext_TacticalGameRule(Frame.GetContext());
		if (Context == none || Context.GameRuleType != eGameRule_UnitGroupTurnBegin)
		{
			continue;
		}
		foreach Frame.IterateByClassType(class'XComGameState_AIGroup', Group)
		{
			if (Group.TeamName == eTeam_XCom && Group.m_arrMembers.Length > 0 && (class'CoopTactical'.static.SharedTurns()
				|| class'CoopTactical'.static.ControllerOfInitiative(Group) == class'CoopRole'.static.LocalSlot()))
			{
				return XComGameState_Player(History.GetGameStateForObjectID(Context.PlayerRef.ObjectID,, i)).PlayerTurnCount;
			}
		}
	}
	return 0;
}

// The mission on this map has ended: the history holds the game's end frame (X2TacticalGameRuleset.EndBattle, also
// the one of another machine's turn) after this map's start state. The mission's end screens follow on this map. A
// transfer to the mission's next map makes no end frame.
static function bool MissionEnded()
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule Context;
	local int i, StartIndex;

	History = `XCOMHISTORY;
	StartIndex = History.FindStartStateIndex();
	for (i = History.GetNumGameStates() - 1; i > StartIndex; --i)
	{
		Context = XComGameStateContext_TacticalGameRule(History.GetGameStateFromHistory(i).GetContext());
		if (Context != none && Context.GameRuleType == eGameRule_TacticalGameEnd)
		{
			return true;
		}
	}
	return false;
}

// Host: the guests that acknowledged this mission's history since they took their slots (CoopDropWait.HasMission).
// The host tells a guest to load the mission map as it notes the ack (CoopTacticalNet: "telling it to load the map").
static function int GuestsWithMission()
{
	local int Slot, Count;

	for (Slot = class'XComGameState_CoopCampaign'.const.SLOT_HOST + 1; Slot < class'CoopDropWait'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopDropWait'.static.HasMission(Slot))
		{
			Count++;
		}
	}
	return Count;
}

// Host: the guests that watch the mission (CoopDropWait.IsReady).
static function int GuestsWatching()
{
	local int Slot, Count;

	for (Slot = class'XComGameState_CoopCampaign'.const.SLOT_HOST + 1; Slot < class'CoopDropWait'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopDropWait'.static.IsReady(Slot))
		{
			Count++;
		}
	}
	return Count;
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= PollSeconds;
	PressLeft -= PollSeconds;
	CheckWait();
}

// @endturn, @passturns: End Turn is pressed 1 s into the wait and every 3 s after that.
function bool PressDue()
{
	if (PressLeft > 0)
	{
		return false;
	}
	PressLeft += 3.0f;
	return true;
}

// Ends the wait once its state is there or its seconds are up; the last look comes as WaitLeft reaches 0.
function CheckWait()
{
	local bool bMet;
	local int Turn;
	local TDialogueBoxData Dialog;
	local CoopHUDScreen CoopHUD;

	if (WaitKind == 'Conn')
	{
		// HasConnections() is already true while a server only listens, so wait for the join event
		bMet = class'CoopHarnessNet'.default.bPeerJoined;
	}
	else if (WaitKind == 'Hist')
	{
		bMet = `XCOMHISTORY.GetNumGameStates() >= WaitArg;
	}
	else if (WaitKind == 'Baton')
	{
		bMet = class'CoopSession'.default.bHasBaton;
	}
	else if (WaitKind == 'Joins')
	{
		bMet = class'CoopHarnessNet'.default.JoinCount >= WaitArg;
	}
	else if (WaitKind == 'MissionAck')
	{
		bMet = GuestsWithMission() >= WaitArg;
	}
	else if (WaitKind == 'Closed')
	{
		bMet = class'CoopHarnessNet'.default.ClosedCount >= WaitArg;
	}
	else if (WaitKind == 'Loaded')
	{
		bMet = class'CoopHarnessNet'.default.LoadedCount >= WaitArg;
	}
	else if (WaitKind == 'Watchers')
	{
		bMet = GuestsWatching() >= WaitArg;
	}
	else if (WaitKind == 'NoBaton')
	{
		bMet = !class'CoopSession'.default.bHasBaton;
	}
	else if (WaitKind == 'Tutorial')
	{
		bMet = `TUTORIAL != none && `TUTORIAL.IsInState('WaitForPlayerInput');
		if (bMet)
		{
			`log("waittutorial: the tutorial waits for the player",, 'CoopHarness');
		}
	}
	else if (WaitKind == 'MyTurn')
	{
		CloseChosenReveal();
		bMet = IsMyXComTurn();
	}
	else if (WaitKind == 'Watching')
	{
		bMet = class'CoopSession'.static.InTactical() && `TACTICALRULES.IsInState('PerformingReplay')
			&& XComTacticalGRI(WorldInfo.GRI).ReplayMgr.IsInState('PlayingReplay');
	}
	else if (WaitKind == 'Turn')
	{
		CloseChosenReveal();
		Turn = class'CoopSession'.static.InTactical() ? OwnGroupTurn() : 0;
		bMet = Turn >= WaitArg;
		if (bMet)
		{
			bTurnOver = !IsMyXComTurn() && !class'CoopTactical'.static.SharedTurns();
			`log("waitturn: this copy's group began its turn in XCom turn" @ Turn
				$ (bTurnOver ? "; the game has ended it (none of its soldiers could act)" : ""),, 'CoopHarness');
		}
	}
	else if (WaitKind == 'EndTurn')
	{
		// PerformEndTurn returns false and does nothing while an action is still being shown (a Chosen's Corrupt,
		// corruptguest 2026-11-17): the host's next @waitmyturn then returned at once and its turn count ran ahead
		// of the game. Ask again every 3 s (PressDue) until the group whose turn this step ended is no longer active.
		// The next group can be this machine's too, a guest's group the host plays while that guest is away: its turn
		// is the next @endturn's to end.
		bMet = !IsMyXComTurn() || `TACTICALRULES.CachedUnitActionInitiativeRef.ObjectID != EndTurnInitiative;
		if (!bMet && PressDue())
		{
			`log("endturn retry result=" $ class'CoopFormat'.static.BoolStr(XComTacticalController(GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput)),, 'CoopHarness');
		}
	}
	else if (WaitKind == 'PassTurns')
	{
		// the guest's world keeps running under the host's mission summary until its player closes it (a guest's
		// history never gets the end frame), so the summary also ends the passing
		bMet = !class'CoopSession'.static.InTactical() || MissionEnded() || `SCREENSTACK.IsInStack(class'CoopMissionSummaryView');
		if (!bMet && PressDue() && IsMyXComTurn())
		{
			`log("passturns: endturn result=" $ class'CoopFormat'.static.BoolStr(XComTacticalController(GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput)),, 'CoopHarness');
		}
	}
	else if (WaitKind == 'GrantReq')
	{
		bMet = class'CoopSession'.default.bGrantRequested; // the partner asked while our edit screen is open
	}
	else if (WaitKind == 'Prompt')
	{
		bMet = class'CoopBatonPrompt'.default.bOpen; // a guest asked this holder for the baton
	}
	else if (WaitKind == 'Sent')
	{
		bMet = class'CoopSession'.static.BatchSettled();
	}
	else if (WaitKind == 'Fp')
	{
		CloseChosenReveal();    // a shared mission's Chosen card holds the game (the host waits for this machine to show it)
		// a merge can arrive after the command that follows it, so compare until the merge is in
		bMet = class'CoopHarnessNet'.default.PartnerFp != "" && class'CoopHarnessNet'.default.PartnerFp == class'CoopSession'.static.Fingerprint();
		if (bMet)
		{
			class'CoopHarnessNet'.default.PartnerFp = "";
		}
	}
	else if (WaitKind == 'Signal')
	{
		bMet = class'CoopHarnessNet'.default.SignalCount > 0;
		if (bMet)
		{
			class'CoopHarnessNet'.default.SignalCount--;
		}
	}
	else if (WaitKind == 'PostMission')
	{
		// the game's post-mission sequence ends with ExitPostMissionSequence, which clears the HQ's mission.
		// WaitArg 1: until the after-action report takes input; AfterAction leaves it open.
		if (WaitArg == 1)
		{
			bMet = class'CoopExperiments'.static.EnsureSpawned(self).AfterAction(true);
		}
		else
		{
			bMet = XComHeadquartersGame(WorldInfo.Game) != none && `XCOMHQ.MissionRef.ObjectID == 0;
			if (!bMet)
			{
				class'CoopExperiments'.static.EnsureSpawned(self).AfterAction();
			}
		}
	}
	else if (WaitKind == 'Save')
	{
		bMet = bSaveWritten;
	}
	else if (WaitKind == 'Guests')
	{
		bMet = class'CoopRole'.static.GuestsReached(WaitArg);
	}
	else if (WaitKind == 'GuestLogs')
	{
		bMet = class'CoopGuestLogLink'.default.LogsIn >= WaitArg;
	}
	else if (WaitKind == 'Refused')
	{
		bMet = class'CoopJoin'.default.bRefused;
	}
	else if (WaitKind == 'Marks')
	{
		bMet = class'CoopHarnessNet'.default.MarkCount >= WaitArg;
	}
	else if (WaitKind == 'MarkHeld')
	{
		// the hold took its mark (CoopTacticalNet sets TestMarkHoldSeconds to 0 as it holds one)
		bMet = class'CoopTacticalNet'.default.TestMarkHoldSeconds == 0;
	}
	else if (WaitKind == 'InData')
	{
		bMet = `XCOMNETMANAGER.InGameData.Length >= WaitArg;
	}
	else if (WaitKind == 'Resync')
	{
		bMet = class'CoopResync'.default.Finished >= WaitArg;
	}
	else if (WaitKind == 'Line')
	{
		// the status line has the text and its box shows it: the box takes a new text at its next refresh (0.5 s), and a
		// shot 0.3 s after the status line changed showed the old one (run 20261209-154301-test_gallery[shared]-8jq00ycj)
		bMet = InStr(Locs(class'CoopStatusLine'.static.Text()), Locs(WaitText)) != INDEX_NONE
			&& class'CoopWaitPanel'.static.ShowsLine(self, WaitText);
	}
	else if (WaitKind == 'LineGone')
	{
		bMet = InStr(Locs(class'CoopStatusLine'.static.Text()), Locs(WaitText)) == INDEX_NONE;
	}
	else if (WaitKind == 'Counter')
	{
		bMet = InStr(Locs(class'CoopTurnCounter'.static.Shown()), Locs(WaitText)) != INDEX_NONE;
	}
	else if (WaitKind == 'Activity')
	{
		bMet = InStr(Locs(class'CoopActivity'.static.TextOf(WaitArg)), Locs(WaitText)) != INDEX_NONE;
	}
	else if (WaitKind == 'MapLoaded')
	{
		foreach WorldInfo.DynamicActors(class'CoopHUDScreen', CoopHUD)
		{
			bMet = true;
			break;
		}
	}
	else if (WaitKind == 'Loading')
	{
		bMet = class'CoopMissionLoading'.default.bActive && InStr(Locs(class'CoopMissionLoading'.static.Title()
			@ "/" @ class'CoopMissionLoading'.static.StepText(class'CoopMissionLoading'.default.Step)
			@ "/" @ class'CoopMissionLoading'.static.NoAnswerLine() @ "/" @ class'CoopMissionLoading'.static.Hint()
			@ "/" @ class'CoopMissionLoading'.static.StopLabel()), Locs(WaitText)) != INDEX_NONE;
	}
	else if (WaitKind == 'Toast')
	{
		// and the game's notices draw every banner posted (CoopContentTests.NoticesDrawn): a toast goes there as a new
		// banner, whose list item draws a frame or more later; a shot 1.1 s after the toast was posted, past a GPU
		// stall, showed it not yet drawn (run 20261209-163749-test_gallery[avenger]-z0824s8e, state "notice")
		bMet = InStr(Locs(class'CoopToastPanel'.static.ToastShown(self)), Locs(WaitText)) != INDEX_NONE
			&& class'CoopContentTests'.static.NoticesDrawn();
	}
	else if (WaitKind == 'Dialog')
	{
		bMet = `PRESBASE.Get2DMovie().DialogBox.ShowingDialog() && `PRESBASE.Get2DMovie().DialogBox.GetTopDialogBoxData(Dialog)
			&& InStr(Locs(Dialog.strTitle), Locs(WaitText)) != INDEX_NONE;
	}
	else if (WaitKind == 'Banner')
	{
		bMet = InStr(Locs(class'CoopTurnBannerPanel'.static.Shown(self)), Locs(WaitText)) != INDEX_NONE;
	}
	else if (WaitKind == 'AskBaton')
	{
		bMet = class'CoopPlayersPanel'.static.Click(self, 'ask');
	}
	else if (WaitKind == 'BannerGone')
	{
		bMet = class'CoopTurnBannerPanel'.static.Shown(self) == "";
	}
	else if (WaitKind == 'ChatSend')
	{
		bMet = class'CoopChat'.static.HarnessSend(WaitText);
		if (!bMet && WaitLeft <= 0)
		{
			`log("chatsend: no input row opened in time; window hidden by a screen=" $ class'CoopFormat'.static.BoolStr(class'CoopChat'.default.bHidden),, 'CoopHarness');
		}
	}
	else if (WaitKind == 'ShotHud')
	{
		bMet = HudRefreshes() != WaitArg;
		if (!bMet && WaitLeft <= 0)
		{
			`log("shot: the co-op HUD has not refreshed in" @ SHOT_HUD_SECONDS @ "s; the shot shows it as it is",, 'CoopHarness');
			bMet = true;
		}
		if (bMet && ShotNow())
		{
			return;
		}
	}
	else if (WaitKind == 'Shot')
	{
		// a red screen at each poll: at the wait's end the shot shows the screen as it is (its LogDrawn lines say what)
		bMet = !class'CoopContentTests'.static.CloseRedScreens() || WaitLeft <= 0;
		if (bMet)
		{
			class'CoopContentTests'.static.TakeShot();
		}
	}
	else if (WaitKind == 'UnitAt')
	{
		// @galleryunitat: the camera has the selected unit's foot where the step asked (CoopGallerySteps.UnitAt)
		bMet = class'CoopGallerySteps'.static.UnitAt(WaitText, WaitLeft <= 0);
	}
	else if (WaitKind == 'MovieOver')
	{
		bMet = class'CoopSharedMovie'.default.OverCount >= WaitArg;
	}
	else if (WaitKind == 'Camera')
	{
		// the look has arrived (X2Camera_LookAtLocation.HasArrived): a @shot during its move had the marks off screen
		// (run 20261209-153957-test_gallery[presence]-8_q1egbi: shot 0.22 s after @lookmarks, the aimed-at ring not drawn)
		bMet = LookCam != none && LookCam.HasArrived;
		if (!bMet && WaitLeft <= 0)
		{
			`log("camera: the look at" @ WaitText @ "has not arrived after" @ ACT_WAIT_SECONDS @ "s (a camera of a higher priority holds the view)",, 'CoopHarness');
		}
		if (bMet)
		{
			`log("camera: the look at" @ WaitText @ "has arrived",, 'CoopHarness');
		}
	}
	else if (WaitKind == 'PauseMenu')
	{
		bMet = PauseMenuReady(WaitLeft <= 0);
	}
	else if (WaitKind == 'PauseKey')
	{
		bMet = PauseMenuReady(WaitLeft <= 0) && PauseKey(WaitText, WaitLeft <= 0);
	}
	else if (WaitKind == 'PausePick')
	{
		bMet = PausePick(WaitText, WaitLeft <= 0);
	}
	else if (WaitKind == 'Click')
	{
		bMet = ClickUI(name(WaitText), WaitLeft <= 0);
	}
	else if (WaitKind == 'StartWithout')
	{
		bMet = ClickUI('CoopStartWithoutButton', false);
		if (!bMet && WaitLeft <= 0)
		{
			`log("startwithout: no Start without button in" @ START_WITHOUT_SECONDS @ "s: no guest holds the mission",, 'CoopHarness');
			bMet = true;
		}
	}
	else if (WaitKind == 'ClickRow')
	{
		bMet = class'CoopGallerySteps'.static.ClickRow(name(Left(WaitText, InStr(WaitText, " "))), Mid(WaitText, InStr(WaitText, " ") + 1), WaitLeft <= 0);
	}
	else if (WaitKind == 'Grow')
	{
		bMet = GrowWhenLoaded();
	}
	else if (WaitKind == 'Geoscape')
	{
		bMet = GeoscapeWhenArrived(WaitLeft <= 0);
	}
	else if (WaitKind == 'PressKey')
	{
		bMet = PressKeyWhenReady(name(WaitText), WaitLeft <= 0);
	}
	else if (WaitKind == 'CheatStart')
	{
		bMet = !CheatStartRuns();
	}
	if (bMet || WaitLeft <= 0)
	{
		`log("wait" @ WaitKind @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		TestEvent("wait", JStr("wait", string(WaitKind)) $ "," $ JStr("result", bMet ? "met" : "timeout"));
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		WaitKind = '';
		default.NextStep = NextStep;
		ScheduleNext();
	}
}

// @flashprobe: one log line for each name in Names, a clip of the second counter's Flash movie clip.
function ProbeCounter(string Names)
{
	local UISpecialMissionHUD_TurnCounter Counter;
	local array<string> Parts;
	local string Path;
	local int i;

	Counter = class'CoopTurnCounter'.static.Widget();
	if (Counter == none)
	{
		`log("flash probe: no counter",, 'CoopHarness');
		return;
	}
	ParseStringIntoArray(Names, Parts, " ", true);
	for (i = 0; i < Parts.Length; i++)
	{
		Path = string(Counter.MCPath) $ (Parts[i] == "." ? "" : "." $ Parts[i]);
		`log("flash probe" @ Parts[i] $ ": w=" $ Counter.Movie.GetVariableNumber(Path $ "._width") @ "h=" $ Counter.Movie.GetVariableNumber(Path $ "._height")
			@ "x=" $ Counter.Movie.GetVariableNumber(Path $ "._x") @ "y=" $ Counter.Movie.GetVariableNumber(Path $ "._y")
			@ "visible=" $ Counter.Movie.GetVariableBool(Path $ "._visible"),, 'CoopHarness');
	}
}

function RunHarnessCommand(string Cmd)
{
	if (Cmd ~= "endturn" && bTurnOver)
	{
		bTurnOver = false;
		`log("endturn: the game has ended this copy's turn already",, 'CoopHarness');
		return;
	}
	if (Cmd ~= "endturn" && IsMyXComTurn())
	{
		// end the turn, then wait until it is really over (see 'EndTurn' in CheckWait)
		EndTurnInitiative = `TACTICALRULES.CachedUnitActionInitiativeRef.ObjectID;
		`log("endturn result=" $ class'CoopFormat'.static.BoolStr(XComTacticalController(GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput)),, 'CoopExp');
		StartWait('EndTurn', 0);
		WaitLeft = 60.0f;
		return;
	}
	if (Cmd ~= "quit")
	{
		GetALocalPlayerController().ConsoleCommand("exit");
	}
	else if (Cmd ~= "netinfo")
	{
		`log("net server=" $ class'CoopFormat'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection()) @ "client=" $ class'CoopFormat'.static.BoolStr(`XCOMNETMANAGER.HasClientConnection())
			@ "connections=" $ class'CoopFormat'.static.BoolStr(`XCOMNETMANAGER.HasConnections()) @ "list:" @ class'CoopHarnessNet'.static.ConnectionNames(),, 'CoopHarness');
	}
	else if (Cmd ~= "keptcontexts")
	{
		// "@keptcontexts": the contexts the network manager keeps until a map change (CoopWorldCleanup), and how many
		// hold a component a projectile touched, an actor of the map
		LogKeptContexts();
	}
	else if (Left(Cmd, 5) ~= "host ")
	{
		class'CoopLink'.static.HostOpen(int(Mid(Cmd, 5)));
	}
	else if (Left(Cmd, 12) ~= "ignorebeats ")
	{
		// "@ignorebeats SLOT SECONDS", host: player SLOT's beats go unheard, as if its sends were lost on the way while
		// the host's still reach it (CoopHeartbeat.CheckDeaf on that guest)
		class'CoopHeartbeat'.static.IgnoreBeats(Mid(Cmd, 12));
	}
	else if (Left(Cmd, 9) ~= "hostcoop ")
	{
		// the co-op screen's "Host co-op" on this port: makes the campaign a co-op one, then opens the server
		class'CoopLink'.default.DefaultPort = int(Mid(Cmd, 9));
		class'CoopMenu'.static.HostFromAvenger();
	}
	else if (Left(Cmd, 8) ~= "connect ")
	{
		Connect(Mid(Cmd, 8));
	}
	else if (Left(Cmd, 14) ~= "blockonaccept ")
	{
		// "@blockonaccept CIN_TP_PostIntro": when the engine accepts the next connection, the game blocks while it
		// plays this movie, inside the accept (CoopHarnessNet.BlockNextAccept, BlockForMovie)
		class'CoopHarnessNet'.static.BlockNextAccept(Mid(Cmd, 14));
		`log("blockonaccept: the next accepted connection blocks the game for" @ Mid(Cmd, 14),, 'CoopHarness');
	}
	else if (Cmd ~= "ping")
	{
		class'CoopHarnessNet'.static.SendCommand("CoopPing");
	}
	else if (Cmd ~= "sendfp")
	{
		// barrier, sender side: the partner's @waitfp waits until its campaign fingerprint equals this one
		class'CoopHarnessNet'.static.SendFingerprint();
	}
	else if (Cmd ~= "waitfp")
	{
		StartWait('Fp', 0);
	}
	else if (Left(Cmd, 7) ~= "waitfp ")
	{
		// "@waitfp 500": a longer wait (the partner plays the Geoscape for minutes first)
		StartWait('Fp', 0);
		WaitLeft = float(Mid(Cmd, 7));
	}
	else if (Cmd ~= "waitsent")
	{
		// the frames this holder made on the strategy layer have gone out in batches the partner acknowledged, so the
		// next frames go out in a batch of their own
		StartWait('Sent', 0);
	}
	else if (Cmd ~= "signal")
	{
		// barrier, sender side: the partner's @waitsignal ends. A signal carries no state, for waits whose condition is
		// a moment on this copy (@waitscanning) that no fingerprint shows.
		class'CoopHarnessNet'.static.SendCommand("CoopTestSignal");
		`log("signal sent",, 'CoopHarness');
	}
	else if (Left(Cmd, 11) ~= "waitsignal ")
	{
		// "@waitsignal SECONDS": the partner's @signal arrived (one is kept until a wait takes it)
		StartWait('Signal', 0);
		WaitLeft = float(Mid(Cmd, 11));
	}
	else if (Cmd ~= "waitconn")
	{
		StartWait('Conn', 0);
	}
	else if (Left(Cmd, 9) ~= "waitconn ")
	{
		// "@waitconn 900": a longer wait (two-PC runs: the other PC's player starts the guest by hand)
		StartWait('Conn', 0);
		WaitLeft = float(Mid(Cmd, 9));
	}
	else if (Left(Cmd, 9) ~= "waithist ")
	{
		StartWait('Hist', int(Mid(Cmd, 9)));
	}
	else if (Cmd ~= "newcampaign")
	{
		StartDebugCampaign();
	}
	else if (Left(Cmd, 8) ~= "newgame ")
	{
		// "@newgame tutorial|notutorial": the main menu's new game, the difficulty screen at Veteran with the tutorial on
		// or off; its buttons go on (@clickui difficultyLaunchButton, then narrativeLaunchButton or the Ironman screen's)
		NewGame(Mid(Cmd, 8) ~= "tutorial");
	}
	else if (Cmd ~= "coopbox")
	{
		CoopBox();
	}
	else if (Cmd ~= "waittutorial")
	{
		// the tutorial mission waits for the player's first input (XComTutorialMgr)
		StartWait('Tutorial', 0);
		WaitLeft = 900.0f;
	}
	else if (Cmd ~= "avenger")
	{
		ClearShellLiveDelegates();
		GetALocalPlayerController().ConsoleCommand("open Avenger_Root?game=XComGame.XComHeadQuartersGame");
	}
	else if (Cmd ~= "mirror")
	{
		ClearShellLiveDelegates();
		class'CoopSession'.default.bEnterAsMirror = true;
		GetALocalPlayerController().ConsoleCommand("open Avenger_Root?game=XComGame.XComHeadQuartersGame");
	}
	else if (Cmd ~= "baton")
	{
		class'CoopSession'.static.SetBaton(true);
	}
	else if (Cmd ~= "nobaton")
	{
		class'CoopSession'.static.SetBaton(false);
	}
	else if (Cmd ~= "batonreq")
	{
		class'CoopSession'.static.RequestBaton();
	}
	else if (Left(Cmd, 12) ~= "batonanswer ")
	{
		// "@batonanswer yes|no": answer the holder's "hand over control?" prompt (CoopBatonPrompt)
		class'CoopBatonPrompt'.static.CloseDialog();
		class'CoopBatonPrompt'.static.Answer(Mid(Cmd, 12) ~= "yes");
	}
	else if (Cmd ~= "grant")
	{
		// unrequested, e.g. right after a frame: tests the command/merge race. A guest grants to the host, the host to
		// its first guest.
		class'CoopSession'.static.GrantBaton((class'CoopRole'.static.IsHost() && class'CoopRole'.default.ConnectedSlots.Length > 0)
			? class'CoopRole'.default.ConnectedSlots[0] : class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	}
	else if (Cmd ~= "waitbaton")
	{
		StartWait('Baton', 0);
	}
	else if (Left(Cmd, 10) ~= "waitjoins ")
	{
		StartWait('Joins', int(Mid(Cmd, 10))); // N-th PlayerJoined (a rejoin is the 2nd)
	}
	else if (Left(Cmd, 15) ~= "waitmissionack ")
	{
		// host: N guests acknowledged this mission's history, so the host has told each to load the mission map: a
		// step after it runs while they load
		StartWait('MissionAck', int(Mid(Cmd, 15)));
	}
	else if (Left(Cmd, 11) ~= "waitclosed ")
	{
		StartWait('Closed', int(Mid(Cmd, 11)));
	}
	else if (Left(Cmd, 11) ~= "waitloaded ")
	{
		// host: the N-th "CoopLoaded" from a guest (it finished loading a map; the host sends merges again)
		StartWait('Loaded', int(Mid(Cmd, 11)));
	}
	else if (Left(Cmd, 13) ~= "waitwatchers ")
	{
		// host: N guests watch the mission (CoopDropWait.IsReady: they count at the next XCom turn's squad split)
		StartWait('Watchers', int(Mid(Cmd, 13)));
	}
	else if (Cmd ~= "waitnobaton")
	{
		StartWait('NoBaton', 0);
	}
	else if (Cmd ~= "waitmyturn")
	{
		// one of this copy's own XCom groups has the initiative (not while handing over or watching)
		StartWait('MyTurn', 0);
		WaitLeft = 600.0f;
	}
	else if (Cmd ~= "waitwatching")
	{
		// this copy watches another machine's turn on a mission map (CoopTacticalRuleset: "watching from frame")
		StartWait('Watching', 0);
		WaitLeft = 600.0f;
	}
	else if (Left(Cmd, 9) ~= "waitturn ")
	{
		// "@waitturn 3": one of this copy's XCom groups has begun its turn in XCom turn 3 or later. The game passes
		// over a group none of whose soldiers can act (stunned, unconscious, in stasis) right after beginning it,
		// too fast for @waitmyturn's poll: this wait still counts that turn.
		bTurnOver = false;
		StartWait('Turn', int(Mid(Cmd, 9)));
		WaitLeft = 600.0f;
	}
	else if (Cmd ~= "passturns")
	{
		// end each turn the game gives this copy after its scripted turns (another copy's group passed over in its
		// last round gives this one a round more) until the mission ends on this map (its end screens follow here)
		// or this copy leaves the map, at the mission's end or a transfer to the mission's next map: the next map's
		// harness goes on with the next step
		StartWait('PassTurns', 0);
		WaitLeft = 900.0f;
	}
	else if (Cmd ~= "waitstrategy")
	{
		// met once the Avenger is loaded, and after a @connect once that host's join came (Switched); on any other map,
		// or on the Avenger of the campaign this copy played before the @connect, this step runs again on the next map.
		// After @newcampaign, also once the debug campaign's start has made its frames (CheatStartRuns).
		if (XComHeadquartersGame(WorldInfo.Game) == none || !Switched(Cmd))
		{
			NextStep--;
			default.NextStep = NextStep;
			StartWait('MapChange', 0);
			WaitLeft = 900.0f;
		}
		else if (CheatStartRuns())
		{
			StartWait('CheatStart', 0);
			WaitLeft = 60.0f;
		}
	}
	else if (Cmd ~= "waittactical")
	{
		// met once a mission map is loaded, and after a @connect once that host's join came (Switched); on any other map
		// this step runs again on the next map
		if (!class'CoopSession'.static.InTactical() || !Switched(Cmd))
		{
			NextStep--;
			default.NextStep = NextStep;
			StartWait('MapChange', 0);
			WaitLeft = 900.0f;
		}
	}
	else if (Cmd ~= "waitmapchange")
	{
		// never met on this map: the next map's harness continues with the next step
		StartWait('MapChange', 0);
		WaitLeft = 900.0f;
	}
	else if (Cmd ~= "waitpostmission" || Cmd ~= "waitpostmission UIAfterAction")
	{
		// after the mission ended: click through its end (summary, drop-ship, after action, loot, recaps; one
		// stage a second) until the post-mission sequence on the Avenger is over, or with "UIAfterAction" until
		// the after-action report takes input (its soldiers logged: CoopExperiments.LogAfterAction). Off the
		// Avenger it is never met, and this step runs again on the next map.
		if (XComHeadquartersGame(WorldInfo.Game) == none)
		{
			NextStep--;
			default.NextStep = NextStep;
		}
		StartWait('PostMission', Cmd ~= "waitpostmission" ? 0 : 1);
		WaitLeft = 900.0f;
	}
	else if (Cmd ~= "waitprompt")
	{
		// the holder's "hand over control?" prompt is up (answer it with @batonanswer yes|no)
		StartWait('Prompt', 0);
	}
	else if (Left(Cmd, 14) ~= "waitguestlogs ")
	{
		// host: N whole guest logs arrived in this game (CoopGuestLogLink.LogsIn), for whatever reason each was sent
		StartWait('GuestLogs', int(Mid(Cmd, 14)));
	}
	else if (Cmd ~= "waitgrantreq")
	{
		StartWait('GrantReq', 0);
	}
	else if (Left(Cmd, 11) ~= "waitguests ")
	{
		// host: exactly N guests are on the Avenger with the current campaign (0: every guest has left), now or at any
		// moment since the step began (CoopRole.GuestsReached).
		// "@waitguests 0 600": a longer wait, for a guest that vanished without closing its connection (the host
		// notices it after CoopHeartbeat's silence, or the engine's InitialConnectTimeout)
		class'CoopRole'.default.LeaveCounts = 0;
		StartWait('Guests', int(Mid(Cmd, 11)));
		if (InStr(Mid(Cmd, 11), " ") != -1)
		{
			WaitLeft = float(Mid(Cmd, 12 + InStr(Mid(Cmd, 11), " ")));
		}
	}
	else if (Left(Cmd, 10) ~= "waitmarks ")
	{
		// guest: N batches of a history have arrived (the host's "CoopHistoryMark" after each)
		StartWait('Marks', int(Mid(Cmd, 10)));
	}
	else if (Left(Cmd, 11) ~= "waitindata ")
	{
		// guest: N pieces of a history wait in InGameData, so a history of at least N pieces is arriving (the engine
		// applies one only once all its pieces are in)
		StartWait('InData', int(Mid(Cmd, 11)));
		WaitLeft = 600.0f;
	}
	else if (Cmd ~= "indata")
	{
		InData();
	}
	else if (Left(Cmd, 11) ~= "waitresync ")
	{
		// guest: N resyncs loaded here; host: N reports of a guest that loaded one (CoopResync)
		StartWait('Resync', int(Mid(Cmd, 11)));
	}
	else if (Cmd ~= "waitrefused")
	{
		// either side: the mod check refused a join (the guest's own, or one on the host)
		StartWait('Refused', 0);
	}
	else if (Left(Cmd, 12) ~= "answerdelay ")
	{
		// guest: answer the host's mod list this many seconds late (a join whose check still runs)
		class'CoopModCheck'.default.TestAnswerDelay = int(Mid(Cmd, 12));
		`log("answerdelay" @ class'CoopModCheck'.default.TestAnswerDelay,, 'CoopHarness');
	}
	else if (Left(Cmd, 8) ~= "holdhud ")
	{
		// "@holdhud 20": the Avenger's next HUD comes 20 s late, as on a slow PC: on the Avenger now, or once a
		// mission's end has brought this copy back (the step goes on at once, so @waitpostmission can click
		// through the mission's end)
		default.HoldHudSeconds = int(Mid(Cmd, 8));
		`log("holdhud: the Avenger's next HUD comes" @ default.HoldHudSeconds @ "s late",, 'CoopHarness');
		if (XComHeadquartersGame(WorldInfo.Game) != none)
		{
			SetTimer(0.25f, true, nameof(PollHoldHud));
		}
	}
	else if (Left(Cmd, 5) ~= "port ")
	{
		// the port the co-op screen's "Host co-op" and hosting again after a load use (CoopLink.DefaultPort)
		class'CoopLink'.default.DefaultPort = int(Mid(Cmd, 5));
		`log("port" @ class'CoopLink'.default.DefaultPort,, 'CoopHarness');
	}
	else if (Left(Cmd, 18) ~= "reconnectinterval ")
	{
		// seconds between a guest's connection attempts while it reconnects or retries a join
		// (CoopLink.ReconnectInterval): a guest with a longer one comes back after the others
		class'CoopLink'.default.ReconnectInterval = float(Mid(Cmd, 18));
		`log("reconnectinterval" @ int(class'CoopLink'.default.ReconnectInterval),, 'CoopHarness');
	}
	else if (Left(Cmd, 17) ~= "joinretryseconds ")
	{
		// how long a first join keeps trying before its "no answer" dialog (CoopLink.JoinRetrySeconds)
		class'CoopLink'.default.JoinRetrySeconds = float(Mid(Cmd, 17));
		`log("joinretryseconds" @ int(class'CoopLink'.default.JoinRetrySeconds),, 'CoopHarness');
	}
	else if (Cmd ~= "menurebuild")
	{
		// the main menu builds its bar of buttons again, as UIFinalShell does after a login (UIShell.UpdateMenu)
		if (UIShell(`SCREENSTACK.GetFirstInstanceOf(class'UIShell')) != none)
		{
			UIShell(`SCREENSTACK.GetFirstInstanceOf(class'UIShell')).UpdateMenu();
			`log("menurebuild: the main menu's bar is built again",, 'CoopHarness');
		}
		else
		{
			`log("menurebuild: no main menu",, 'CoopHarness');
		}
	}
	else if (Left(Cmd, 10) ~= "pausepick ")
	{
		StartActWait('PausePick', Mid(Cmd, 10));
	}
	else if (Left(Cmd, 9) ~= "pausekey ")
	{
		StartActWait('PauseKey', Mid(Cmd, 9));
	}
	else if (Cmd ~= "debugtools")
	{
		// "@debugtools": the co-op screen offers the debug actions, as with bShowDebugTools=true (CoopMenu)
		class'CoopMenu'.default.bShowDebugTools = true;
		`log("debugtools: on",, 'CoopHarness');
	}
	else if (Left(Cmd, 11) ~= "coopaction ")
	{
		// "@coopaction host": a click on the open co-op screen's action row (host, steam, dialog, assign, takeover,
		// startwithout; CoopLobbyScreen)
		if (class'CoopLobbyScreen'.static.Click(self, name(Mid(Cmd, 11))))
		{
			`log("coopaction" @ Mid(Cmd, 11) @ "clicked",, 'CoopHarness');
		}
		else
		{
			`log("coopaction" @ Mid(Cmd, 11) @ "not shown or off",, 'CoopHarness');
		}
	}
	else if (Left(Cmd, 8) ~= "holdack ")
	{
		// "@holdack 6": the next partial history's ack waits 6 s, so the sender's hand-over lasts that long
		// (CoopTacticalNet.TestAckHoldSeconds)
		class'CoopTacticalNet'.default.TestAckHoldSeconds = int(Mid(Cmd, 8));
		`log("holdack" @ class'CoopTacticalNet'.default.TestAckHoldSeconds,, 'CoopHarness');
	}
	else if (Left(Cmd, 9) ~= "holdmark ")
	{
		// "@holdmark 15": this game's answer to the next history mark it receives waits 15 s, so the host releases the
		// next batch of that history 15 s later and this game applies the history no sooner (CoopHistoryPacer,
		// CoopTacticalNet.TestMarkHoldSeconds). The step waits until that mark has come. A map load during the wait runs
		// the step again (StartWait), and that run keeps the hold, whose mark may have come already: in run
		// 20261209-101345-test_mission_load_cut[join]-h38uzcsq the mark came 0.7 s before the host quit, the wait's
		// next look came after this guest's reload of the main menu, and the run after it set a new hold whose mark
		// never came. "@holdmark 15 nowait": the same hold, and the steps go on without waiting for its mark (a host
		// that leaves as the guest rejoins may quit before it sends one: run
		// 20261209-104620-test_mission_load_cut[join]-iy3vn11y).
		if (default.HoldMarkStep == CurrentStep + 1)
		{
			`log("holdmark: this step's hold stays after the map load; its mark"
				@ (class'CoopTacticalNet'.default.TestMarkHoldSeconds == 0 ? "came" : "has not come"),, 'CoopHarness');
		}
		else
		{
			default.HoldMarkStep = CurrentStep + 1;
			class'CoopTacticalNet'.default.TestMarkHoldSeconds = int(Mid(Cmd, 9));    // "15 nowait" reads as 15
			`log("holdmark" @ class'CoopTacticalNet'.default.TestMarkHoldSeconds,, 'CoopHarness');
		}
		if (!(Right(Cmd, 7) ~= " nowait"))
		{
			StartWait('MarkHeld', 0);
		}
	}
	else if (Left(Cmd, 10) ~= "holdbatch ")
	{
		// "@holdbatch 10": the next batch of this guest's changes waits 10 s before it goes out
		// (CoopSession.TestBatchHoldSeconds)
		class'CoopSession'.default.TestBatchHoldSeconds = int(Mid(Cmd, 10));
		`log("holdbatch" @ class'CoopSession'.default.TestBatchHoldSeconds,, 'CoopHarness');
	}
	else if (Left(Cmd, 8) ~= "sendcmd ")
	{
		SendCmd(Mid(Cmd, 8));
	}
	else if (Cmd ~= "missingmap")
	{
		// the next mission this guest loads as a watcher names a map the game does not have
		// (CoopTacticalNet.bTestMissingMap): a trip to the mission map that fails
		class'CoopTacticalNet'.default.bTestMissingMap = true;
		`log("missingmap: the next mission map is one the game does not have",, 'CoopHarness');
	}
	else if (Left(Cmd, 9) ~= "waitline ")
	{
		// the status line (CoopStatusLine) contains this text (any case)
		WaitText = Mid(Cmd, 9);
		StartWait('Line', 0);
	}
	else if (Left(Cmd, 13) ~= "waitlinegone ")
	{
		// the status line (CoopStatusLine) no longer contains this text (any case)
		WaitText = Mid(Cmd, 13);
		StartWait('LineGone', 0);
	}
	else if (Left(Cmd, 11) ~= "flashprobe ")
	{
		// "@flashprobe NAME NAME ...": the Flash clips of those names inside the mission HUD's second counter, as
		// "flash probe NAME: w=.. h=.. x=.. y=.. visible=..": how the clips of a widget are found
		ProbeCounter(Mid(Cmd, 11));
	}
	else if (Left(Cmd, 12) ~= "waitcounter ")
	{
		// the turn counter's texts (CoopTurnCounter.Shown: "label / line / dial") contain this text (any case)
		WaitText = Mid(Cmd, 12);
		StartWait('Counter', 0);
	}
	else if (Left(Cmd, 13) ~= "waitactivity ")
	{
		// "@waitactivity SLOT TEXT": what that player does on the Avenger (CoopActivity.TextOf) contains this text
		// (any case)
		WaitText = Mid(Cmd, 13);
		WaitText = Mid(WaitText, InStr(WaitText, " ") + 1);
		StartWait('Activity', int(Mid(Cmd, 13)));
	}
	else if (Cmd ~= "waitmaploaded")
	{
		// this map's co-op HUD is up (CoopHUDScreen.Ensure), and a guest has told its host "map loaded" (the host's
		// @waitloaded counts it). Ensure waits for the game's loading movie, then runs at the next screen's init or
		// CoopLink's tick (once a second). @mainmenu starts the departure's loading movie before the pause menu's init,
		// so a @mainmenu sooner than that leaves the map with no "map loaded" sent.
		StartWait('MapLoaded', 0);
	}
	else if (Left(Cmd, 12) ~= "waitloading ")
	{
		// the loading screen (CoopMissionLoading: its title, step, problem line, hint or button) contains this text
		// (any case)
		WaitText = Mid(Cmd, 12);
		StartWait('Loading', 0);
	}
	else if (Left(Cmd, 10) ~= "loadclock ")
	{
		// "@loadclock SECONDS": the loading screen has been up this long (the test clock, CoopMissionLoading.bTestClock,
		// stands at the screen's start plus SECONDS, which is when Stop waiting shows after 120). "@loadclock off"
		// gives the real clock back.
		class'CoopMissionLoading'.default.bTestClock = !(Mid(Cmd, 10) ~= "off");
		class'CoopMissionLoading'.default.TestClock = class'CoopMissionLoading'.default.StartedAt + int(Mid(Cmd, 10));
		`log("loadclock: the loading screen's clock reads" @ class'CoopMissionLoading'.static.ElapsedSeconds() @ "s",, 'CoopHarness');
	}
	else if (Left(Cmd, 10) ~= "waittoast ")
	{
		// the toast on screen (CoopToastPanel) contains this text (any case), and the game's notices have drawn it
		WaitText = Mid(Cmd, 10);
		StartWait('Toast', 0);
	}
	else if (Left(Cmd, 11) ~= "waitdialog ")
	{
		// the dialog box shows a dialog whose title contains this text (any case)
		WaitText = Mid(Cmd, 11);
		StartWait('Dialog', 0);
	}
	else if (Left(Cmd, 11) ~= "waitbanner ")
	{
		// the turn banner ("ANN'S TURN (player 1)": with its player's slot) or, while another player's turn lasts, the
		// turn counter's text (CoopTurnBannerPanel.Shown) shows this text (any case)
		WaitText = Mid(Cmd, 11);
		StartWait('Banner', 0);
	}
	else if (Cmd ~= "conceal")
	{
		// the XCOM squad enters concealment, as at a mission start that has it (XComTacticalCheatManager.ToggleSquadConcealment)
		ConcealSquad();
	}
	else if (Cmd ~= "ignorerollcalls")
	{
		// this guest no longer answers the host's roll calls (CoopRole.OnRollCall) and makes no connection attempt
		// (CoopLink.TryConnect): a game that hangs while the host still lists its connection
		class'CoopRole'.default.bIgnoreRollCalls = true;
	}
	else if (Left(Cmd, 9) ~= "remember ")
	{
		// "@remember 127.0.0.1 7778 2": the slot this guest asks that host for, as a guest that played there
		// (CoopGuestMemory, saved to XComCoopGuest.ini). "@remember 127.0.0.1 7778 2 Ann": also a join of that
		// host's campaign today, with the host's name, which the Join co-op screen lists (CoopJoinScreen)
		RememberSlot(Mid(Cmd, 9));
	}
	else if (Left(Cmd, 9) ~= "histdump ")
	{
		DumpHistory(int(Mid(Cmd, 9)));
	}
	else if (Cmd ~= "histinfo")
	{
		LogHistoryInfo();
	}
	else if (Left(Cmd, 9) ~= "crewinfo ")
	{
		LogCrewInfo(int(Mid(Cmd, 9)));
	}
	else if (Left(Cmd, 9) ~= "objrange ")
	{
		LogObjectRange(Mid(Cmd, 9));
	}
	else if (Cmd ~= "rooms")
	{
		LogRooms();
	}
	else if (Cmd ~= "hud")
	{
		`HQPRES.ClearUIToHUD(true);
	}
	else if (Cmd ~= "cam")
	{
		LogCamera();
	}
	else if (Cmd ~= "open research")
	{
		`HQPRES.UIChooseResearch(true);
	}
	else if (Cmd ~= "open build")
	{
		`HQPRES.UIBuildFacilities(true);
	}
	else if (Cmd ~= "close")
	{
		`SCREENSTACK.GetCurrentScreen().CloseScreen();
	}
	else if (Left(Cmd, 12) ~= "closescreen ")
	{
		CloseScreenNamed(name(Mid(Cmd, 12)));
	}
	else if (Cmd ~= "screens")
	{
		LogScreens();
	}
	else if (Cmd ~= "time")
	{
		LogTime();
	}
	else if (Left(Cmd, 9) ~= "research ")
	{
		StartResearch(name(Mid(Cmd, 9)));
	}
	else if (Cmd ~= "geoscape")
	{
		// HQ projects complete only while the Geoscape screen exists (XComHQ checks StrategyMap2D); the step opens it
		// once the Avenger has arrived (GeoscapeWhenArrived)
		StartWait('Geoscape', 0);
		WaitLeft = 60.0f;
	}
	else if (Cmd ~= "dismiss")
	{
		Dismiss();
	}
	else if (Cmd ~= "scan")
	{
		`GAME.GetGeoscape().FastForward();
	}
	else if (Cmd ~= "pause")
	{
		`GAME.GetGeoscape().Pause();
	}
	else if (Left(Cmd, 9) ~= "netwatch ")
	{
		NetWatchLeft = float(Mid(Cmd, 9));
		SetTimer(0.05f, true, nameof(NetWatch));
	}
	else if (Left(Cmd, 14) ~= "pendingstress ")
	{
		PendingStress(int(Mid(Cmd, 14)));
	}
	else if (Cmd ~= "autosave")
	{
		// what the camera does when going from the Geoscape back to the Avenger (BaseRoomView)
		`AUTOSAVEMGR.DoAutosave();
	}
	else if (Cmd ~= "quicksave")
	{
		// the tactical F5 key (XComTacticalInput.Key_F5)
		`log("quicksave: checkpoint serializing=" $ class'CoopFormat'.static.BoolStr(`ONLINEEVENTMGR.CheckpointIsSerializing),, 'CoopHarness');
		`AUTOSAVEMGR.DoQuicksave();
	}
	else if (Left(Cmd, 9) ~= "walkback ")
	{
		WalkBack(int(Mid(Cmd, 9)));
	}
	else if (Cmd ~= "save")
	{
		// a new slot, as the save screen does for an empty entry; the next step waits until the game wrote it
		SaveSlot = `AUTOSAVEMGR.GetNextSaveID();
		bSaveWritten = false;
		`log("save slot=" $ SaveSlot @ "frames=" $ `XCOMHISTORY.GetNumGameStates() @ "fp=" $ class'CoopSession'.static.Fingerprint(),, 'CoopHarness');
		StartWait('Save', 0);
		`ONLINEEVENTMGR.SaveGame(SaveSlot, false, false, SaveDone);
	}
	else if (Left(Cmd, 8) ~= "clickui ")
	{
		StartActWait('Click', Mid(Cmd, 8));
	}
	else if (Cmd ~= "startwithout")
	{
		// "@startwithout" (host, in a mission): the launch wait's Start without button (CoopWaitPanel, CoopDropWait), pressed
		// as a click does once it shows; when none shows in START_WITHOUT_SECONDS, the step passes with nothing pressed
		StartActWait('StartWithout', "");
		WaitLeft = START_WITHOUT_SECONDS;
	}
	else if (Left(Cmd, 12) ~= "inputaccept ")
	{
		InputAccept(Mid(Cmd, 12));
	}
	else if (Left(Cmd, 9) ~= "chatsend ")
	{
		// this text in the chat window's open input row, then Enter through the input's raw handler, as the engine
		// sends it; waits for the row to open, as the window may still be loading
		WaitText = Mid(Cmd, 9);
		StartWait('ChatSend', 0);
	}
	else if (Cmd ~= "chatclose")
	{
		// Escape through the input's raw handler, as the engine sends it, while the row is open
		if (!class'CoopChat'.static.HarnessClose())
		{
			`log("chatclose: no chat input open",, 'CoopHarness');
		}
	}
	else if (Left(Cmd, 11) ~= "inputclick ")
	{
		InputClick(int(Mid(Cmd, 11)));
	}
	else if (Cmd ~= "loadnewest")
	{
		LoadNewest(false);
	}
	else if (Cmd ~= "loadnewest tactical")
	{
		LoadNewest(true);    // only saves made inside a mission
	}
	else if (Left(Cmd, 9) ~= "loadfile ")
	{
		LoadFile(Mid(Cmd, 9));
	}
	else if (Left(Cmd, 10) ~= "loadsaved ")
	{
		// "@loadsaved 1": the first save this process made
		if (int(Mid(Cmd, 10)) >= 1 && int(Mid(Cmd, 10)) <= default.SavedFiles.Length)
		{
			LoadFile(default.SavedFiles[int(Mid(Cmd, 10)) - 1]);
		}
		else
		{
			`log("loadsaved" @ Mid(Cmd, 10) @ "not among" @ default.SavedFiles.Length @ "saves",, 'CoopHarness');
		}
	}
	else if (Cmd ~= "loadsaved")
	{
		LoadSaved();
	}
	else if (Cmd ~= "loadscreen")
	{
		`PRESBASE.UILoadScreen();
	}
	else if (Cmd ~= "loadscreenpick")
	{
		LoadScreenPick("");
	}
	else if (Cmd ~= "restartdialog")
	{
		// the pause menu's Restart Mission, as a click on its entry
		if (UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')) != none)
		{
			UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')).RestartMissionDialogue();
			`log("restartdialog",, 'CoopHarness');
		}
		else
		{
			`log("restartdialog: no pause menu",, 'CoopHarness');
		}
	}
	else if (Cmd ~= "loadscreenpicksaved")
	{
		// a click on the entry of the newest file this process saved (@save)
		if (default.SavedFiles.Length > 0)
		{
			LoadScreenPick(default.SavedFiles[default.SavedFiles.Length - 1]);
		}
		else
		{
			`log("loadscreenpicksaved: this process saved nothing",, 'CoopHarness');
		}
	}
	else if (Left(Cmd, 15) ~= "loadscreenpick ")
	{
		// "@loadscreenpick save_Save 12": a click on that file's entry
		LoadScreenPick(Mid(Cmd, 15));
	}
	else if (Left(Cmd, 5) ~= "load ")
	{
		LoadSlot(int(Mid(Cmd, 5)));
	}
	else if (Cmd ~= "verchain")
	{
		VerChain();
	}
	else if (Left(Cmd, 11) ~= "localburst ")
	{
		// frames that are not batched or sent (as if applying remote frames)
		class'CoopSession'.default.bApplyingRemote = true;
		Burst(int(Mid(Cmd, 11)));
		class'CoopSession'.default.bApplyingRemote = false;
	}
	else if (Left(Cmd, 8) ~= "sendvar ")
	{
		SendVariant(int(Mid(Cmd, 8)));
	}
	else if (Cmd ~= "pausemenu")
	{
		// a red screen over the menu takes its focus, and the menu's keys with it (run
		// 20261209-155627-test_firstmission_coop-hbtjzygn): they are closed first, and the step waits until the menu has it
		class'CoopContentTests'.static.CloseRedScreens();
		`PRESBASE.UIPauseMenu();    // the Avenger's or the mission's
		StartActWait('PauseMenu', "");
	}
	else if (Cmd ~= "mainmenu")
	{
		ExitToMainMenu();
	}
	else if (Cmd ~= "savescreen")
	{
		// what the pause menu's Save item does
		`HQPRES.UISaveScreen();
	}
	else if (Left(Cmd, 6) ~= "burst ")
	{
		Burst(int(Mid(Cmd, 6)));
	}
	else if (Cmd ~= "emptyframe")
	{
		// a frame without objects, like the game's "Entered Facility"; SendMergeGameState refuses those
		`XCOMGAME.GameRuleset.SubmitGameState(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: empty frame"));
	}
	else if (Cmd ~= "cancelwait")
	{
		// same path as clicking the dialog's Cancel button
		if (UIProgressDialogue(`SCREENSTACK.GetFirstInstanceOf(class'UIProgressDialogue')) != none)
		{
			UIProgressDialogue(`SCREENSTACK.GetFirstInstanceOf(class'UIProgressDialogue')).OnCancel();
		}
		else
		{
			`log("cancelwait: no dialog",, 'CoopHarness');
		}
	}
	else if (Cmd ~= "dialog")
	{
		RaiseDialog();
	}
	else if (Cmd ~= "dialogcancel")
	{
		// the top dialog's Cancel button (a refused join's dialog)
		if (`PRESBASE.Get2DMovie().DialogBox.ShowingDialog())
		{
			`log("dialogcancel: closing the dialog",, 'CoopHarness');
			`PRESBASE.Get2DMovie().DialogBox.OnCancel();
		}
		else
		{
			`log("dialogcancel: no dialog",, 'CoopHarness');
		}
	}
	else if (Cmd ~= "dialogok")
	{
		// the top dialog's OK or Accept button (the pause menu's "Exit to Main Menu?", a dialog on the main menu)
		if (`PRESBASE.Get2DMovie().DialogBox.ShowingDialog())
		{
			`log("dialogok: accepting the dialog",, 'CoopHarness');
			`PRESBASE.Get2DMovie().DialogBox.OnAccept();
		}
		else
		{
			`log("dialogok: no dialog",, 'CoopHarness');
		}
	}
	else if (Left(Cmd, 13) ~= "dialogokover ")
	{
		// "@dialogokover 3": the mouse's click on the top dialog's OK or Accept button, with the Load screen's row 3
		// under the button
		DialogOkOver(int(Mid(Cmd, 13)));
	}
	else if (Cmd ~= "panel")
	{
		LogPanel();
	}
	else if (Cmd ~= "geoticks")
	{
		LogGeoTicks();
	}
	else if (Cmd ~= "ask")
	{
		class'CoopPlayersPanel'.static.Click(self, 'ask');
	}
	else if (Cmd ~= "askbaton")
	{
		// "@askbaton": the ask row's click, once the row exists (@ask clicks once and ends when it is not there yet)
		StartWait('AskBaton', 0);
		WaitLeft = float(SHORT_WAIT_SECONDS);
	}
	else if (Cmd ~= "waitbannergone")
	{
		// the turn banner of this copy's own turn is gone (CoopTurnBannerPanel.BANNER_SECONDS after it came)
		StartWait('BannerGone', 0);
		WaitLeft = float(SHORT_WAIT_SECONDS);
	}
	else if (Left(Cmd, 13) ~= "waitmovieover")
	{
		// "@waitmovieover [N]": N story movies (1 when none given) are over on every machine, as this copy counts
		// (CoopSharedMovie.Over); a hold for a player on its way and the movie itself can take minutes
		StartWait('MovieOver', Max(int(Mid(Cmd, 14)), 1));
		WaitLeft = 600.0f;
	}
	else if (Left(Cmd, 9) ~= "lookroom ")
	{
		LookAtRoom(int(Mid(Cmd, 9)));
	}
	else if (Left(Cmd, 10) ~= "clearroom ")
	{
		ClearRoom(int(Mid(Cmd, 10)));
	}
	else if (Left(Cmd, 10) ~= "buildroom ")
	{
		BuildRoom(Mid(Cmd, 10));
	}
	else if (Left(Cmd, 10) ~= "construct ")
	{
		Construct(Mid(Cmd, 10));
	}
	else if (!class'CoopExperiments'.static.EnsureSpawned(self).Run(Cmd) && !class'CoopContentTests'.static.Run(Cmd))
	{
		`log("unknown harness command" @ Cmd,, 'CoopHarness');
	}
}

// Before leaving the shell map.
function ClearShellLiveDelegates()
{
	class'CoopTacticalNet'.static.ClearShellLiveDelegates();
}

// New campaign without tutorial and without the first tactical mission (like the dev
// strategy shell's cheat start), then travel to the Avenger.
function StartDebugCampaign()
{
	local XComGameState StartState;
	local XComGameState_CampaignSettings Settings;
	local XComGameState_Objective ObjectiveState;

	ClearShellLiveDelegates();
	StartState = class'XComGameStateContext_StrategyGameRule'.static.CreateStrategyGameStart(, , false, false, true, 1, , , , true);
	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings'));
	Settings.SetStartTime(StartState.TimeStamp);
	Settings.bCheatStart = true;
	Settings.bSkipFirstTactical = true;
	foreach StartState.IterateByClassType(class'XComGameState_Objective', ObjectiveState)
	{
		if (ObjectiveState.GetMyTemplateName() == 'T1_M0_FirstMission')
		{
			ObjectiveState.AlreadyPlayedNarratives.AddItem("X2NarrativeMoments.Strategy.GP_GameIntro");
			ObjectiveState.AlreadyPlayedNarratives.AddItem("X2NarrativeMoments.Strategy.GP_WelcomeToHQ");
			ObjectiveState.AlreadyPlayedNarratives.AddItem("X2NarrativeMoments.Strategy.GP_WelcomeToTheResistance");
		}
	}
	`log("campaign created frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopHarness');
	default.bCheatStartPending = true;
	GetALocalPlayerController().ConsoleCommand("open Avenger_Root?game=XComGame.XComHeadQuartersGame");
}

// The main menu's new game (UIFinalShell): the difficulty screen, at Veteran, with its tutorial checkbox on or off. A
// player who starts without the tutorial has answered the screen's first-time tutorial question.
function NewGame(bool bTutorial)
{
	local UIShellDifficulty Difficulty;

	ClearShellLiveDelegates();
	XComShellPresentationLayer(`PRESBASE).UIDifficulty();
	Difficulty = UIShellDifficulty(`SCREENSTACK.GetFirstInstanceOf(class'UIShellDifficulty'));
	if (Difficulty == none)
	{
		`log("newgame: no difficulty screen (not on the main menu)",, 'CoopHarness');
		return;
	}
	Difficulty.m_iSelectedDifficulty = 1;
	Difficulty.m_bControlledStart = bTutorial;
	Difficulty.m_TutorialMechaItem.Checkbox.SetChecked(bTutorial, false);
	Difficulty.m_bShowedFirstTimeTutorialNotice = true;
	`log("newgame: the difficulty screen at Veteran, tutorial" @ (bTutorial ? "on" : "off"),, 'CoopHarness');
}

// "@coopbox": a click on the new campaign screen's "Co-op campaign" row (CoopNewCampaignRow), as a mouse click does.
function CoopBox()
{
	local CoopNewCampaignRow Row;

	foreach AllActors(class'CoopNewCampaignRow', Row)
	{
		if (Row.bIsVisible)
		{
			Row.Click();
			`log("coopbox: clicked, ticked=" $ class'CoopFormat'.static.BoolStr(class'CoopNewCampaign'.default.bTicked),, 'CoopHarness');
			return;
		}
	}
	`log("coopbox: no visible co-op row on the screen",, 'CoopHarness');
}

// One line that two instances can compare to tell whether they hold the same campaign.
function LogHistoryInfo()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<XComGameState_Unit> Soldiers;
	local string FirstSoldier;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		`log("hist frames=" $ History.GetNumGameStates() @ "hq=none",, 'CoopHarness');
		return;
	}
	Soldiers = XComHQ.GetSoldiers();
	if (Soldiers.Length > 0)
	{
		FirstSoldier = Soldiers[0].GetFullName() $ "#" $ Soldiers[0].ObjectID;
	}
	`log("hist frames=" $ History.GetNumGameStates() @ "index=" $ History.GetCurrentHistoryIndex() @ "fp=" $ class'CoopSession'.static.Fingerprint()
		@ "supplies=" $ XComHQ.GetSupplies() @ "crew=" $ XComHQ.Crew.Length @ "soldiers=" $ Soldiers.Length
		@ "first=" $ FirstSoldier,, 'CoopHarness');
	TestEvent("hist", JNum("frames", History.GetNumGameStates()) $ "," $ JNum("index", History.GetCurrentHistoryIndex())
		$ "," $ JStr("fp", class'CoopSession'.static.Fingerprint()));
}

// One machine-readable line per harness event, "CoopTest: {json}", for the test runner (coopkit).
function TestEvent(string Kind, string Fields)
{
	`log("{" $ JStr("event", Kind) $ "," $ JStr("tag", InstanceTag) $ "," $ Fields $ "}",, 'CoopTest');
}

static function string JStr(string Key, string Value)
{
	return "\"" $ Key $ "\":\"" $ Repl(Repl(Value, "\\", "\\\\"), "\"", "\\\"") $ "\"";
}

static function string JNum(string Key, int Value)
{
	return "\"" $ Key $ "\":" $ Value;
}

// The last Count crew members, plus a check that no two crew entries share an ObjectID
// (objects created on both sides must not reuse each other's IDs).
function LogCrewInfo(int Count)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int i, j, Dups;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		`log("crew hq=none",, 'CoopHarness');
		return;
	}
	for (i = 0; i < XComHQ.Crew.Length; i++)
	{
		for (j = i + 1; j < XComHQ.Crew.Length; j++)
		{
			if (XComHQ.Crew[i].ObjectID == XComHQ.Crew[j].ObjectID)
			{
				Dups++;
			}
		}
	}
	`log("crew count=" $ XComHQ.Crew.Length @ "duplicateIDs=" $ Dups,, 'CoopHarness');
	for (i = Max(0, XComHQ.Crew.Length - Count); i < XComHQ.Crew.Length; i++)
	{
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(XComHQ.Crew[i].ObjectID));
		if (Unit == none)
		{
			`log("crew" @ i @ "id=" $ XComHQ.Crew[i].ObjectID @ "MISSING in history",, 'CoopHarness');
		}
		else
		{
			`log("crew" @ i @ "id=" $ Unit.ObjectID @ "type=" $ Unit.GetMyTemplateName() @ "name=" $ Unit.GetFullName(),, 'CoopHarness');
		}
	}
}

// Every Avenger room: its facility, the map its state asks for and the map actually streamed in.
// "stale" marks a room whose screen does not match the game state.
function LogRooms()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local XGBase AvengerBase;
	local LevelStreaming Level;
	local string Facility, Wanted, Loaded, Stream;
	local int i;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none || XComHeadquartersGame(WorldInfo.Game) == none)
	{
		`log("rooms: not in the strategy layer",, 'CoopHarness');
		return;
	}
	AvengerBase = `GAME.GetGeoscape().m_kBase;
	for (i = 0; i < XComHQ.Rooms.Length; i++)
	{
		Room = XComHQ.GetRoom(i);
		Facility = Room.HasFacility() ? string(Room.GetFacility().GetMyTemplateName()) : "-";
		Wanted = class'XGBase'.static.GetMapname(Room);
		Level = AvengerBase.m_arrLvlStreaming[i];
		Loaded = Level != none ? string(Level.PackageName) : "";
		// streaming state of the room map: loaded level present, visible, meant to be visible
		Stream = Level == none ? "nostream" : ("ld=" $ class'CoopFormat'.static.BoolStr(Level.LoadedLevel != none) $ ",vis=" $ class'CoopFormat'.static.BoolStr(Level.bIsVisible)
			$ ",want=" $ class'CoopFormat'.static.BoolStr(Level.bShouldBeVisible) $ ",pending=" $ class'CoopFormat'.static.BoolStr(Level.bHasLoadRequestPending));
		`log("room" @ i @ "facility=" $ Facility $ (Room.UnderConstruction ? ",building" : "") @ "map=" $ Wanted @ Stream
			@ (Loaded ~= Wanted ? "" : "STALE loaded=" $ Loaded),, 'CoopHarness');
	}
}

function LogPanel()
{
	local CoopPlayersPanel Panel;

	Panel = class'CoopPlayersPanel'.static.Find(self);
	if (Panel == none)
	{
		`log("panel none",, 'CoopHarness');
		return;
	}
	`log(Panel.HarnessLine(),, 'CoopHarness');
}

// "@geoticks": how often the co-op HUD's GeoTick ran on this map, and whether the world is paused now.
function LogGeoTicks()
{
	local CoopHUDScreen HUD;

	foreach AllActors(class'CoopHUDScreen', HUD)
	{
		`log("geo ticks:" @ HUD.GeoTicks @ "paused=" $ class'CoopFormat'.static.BoolStr(WorldInfo.Pauser != none),, 'CoopHarness');
		return;
	}
	`log("geo ticks: no co-op HUD",, 'CoopHarness');
}

// "@keptcontexts"
function LogKeptContexts()
{
	local int Kept, Hits;

	Kept = class'CoopWorldCleanup'.static.KeptContexts(`XCOMNETMANAGER, Hits);
	`log("keptcontexts count=" $ Kept @ "hits=" $ Hits,, 'CoopHarness');
}

// The network manager's send/receive queues: per entry type, state (0 not handled,
// 1 sent, 2 processed) and serialized size; logged only when it changes.
function NetWatch()
{
	local XComGameStateNetworkManager NetMgr;
	local string Line;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.OutGameData.Length; i++)
	{
		Line @= "out" $ i $ "=" $ NetMgr.OutGameData[i].GameDataType $ "/" $ NetMgr.OutGameData[i].PendingState $ "/" $ NetMgr.OutGameData[i].GameStateRaw.Length;
	}
	for (i = 0; i < NetMgr.InGameData.Length; i++)
	{
		Line @= "in" $ i $ "=" $ NetMgr.InGameData[i].GameDataType $ "/" $ NetMgr.InGameData[i].PendingState $ "/" $ NetMgr.InGameData[i].GameStateRaw.Length;
	}
	if (Line != LastNetWatch)
	{
		`log("netq" $ (Line == "" ? " empty" : Line),, 'CoopHarness');
		LastNetWatch = Line;
	}
	NetWatchLeft -= 0.05f;
	if (NetWatchLeft <= 0)
	{
		ClearTimer(nameof(NetWatch));
	}
}

// Count pending states created and discarded (never submitted), as CoopSession.FlushBatch
// does for every batch; no network involved.
function PendingStress(int Count)
{
	local XComGameState Pending;
	local XComGameState_HeadquartersXCom XComHQ;
	local int i;

	for (i = 0; i < Count; i++)
	{
		Pending = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: pending" @ i);
		XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
		Pending.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID);
		`XCOMHISTORY.CleanupPendingGameState(Pending);
	}
	`log("pendingstress" @ Count @ "done",, 'CoopHarness');
}

// Looks up the HQ and every crew member as of each of the last Frames frames, the lookup
// the Avenger's Geoscape map item makes; it walks back through previous versions, which
// crashed on a merged version naming a frame past the end of the history.
function WalkBack(int Frames)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local StateObjectReference Ref;
	local int Index, Found;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	for (Index = History.GetCurrentHistoryIndex(); Index > History.GetCurrentHistoryIndex() - Frames && Index >= 0; Index--)
	{
		if (History.GetGameStateForObjectID(XComHQ.ObjectID,, Index) != none)
		{
			Found++;
		}
		foreach XComHQ.Crew(Ref)
		{
			if (History.GetGameStateForObjectID(Ref.ObjectID,, Index) != none)
			{
				Found++;
			}
		}
	}
	`log("walkback frames=" $ Frames @ "found=" $ Found,, 'CoopHarness');
}

// Ways of sending the HQ as a merge state, to find the step that cuts the sender's own
// version chain (CoopSession.FlushBatch did it). 1: pending state, send, discard (FlushBatch);
// 2: pending state, discard, no send; 3: pending state, send, never discarded;
// 4: a submitted frame, then send that frame.
function SendVariant(int Variant)
{
	local XComGameStateHistory History;
	local XComGameState Batch;
	local XComGameState_HeadquartersXCom XComHQ;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Batch = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: send variant" @ Variant);
	Batch.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID);
	if (Variant == 4)
	{
		class'CoopSession'.default.bApplyingRemote = true;
		`XCOMGAME.GameRuleset.SubmitGameState(Batch);
		class'CoopSession'.default.bApplyingRemote = false;
		`XCOMNETMANAGER.SendMergeGameState(History.GetGameStateFromHistory(-1));
	}
	else
	{
		if (Variant != 2)
		{
			`XCOMNETMANAGER.SendMergeGameState(Batch);
		}
		if (Variant != 3)
		{
			History.CleanupPendingGameState(Batch);
		}
	}
	`log("sendvar" @ Variant @ "done frame=" $ History.GetCurrentHistoryIndex(),, 'CoopHarness');
}

function SaveDone(bool bWasSuccessful)
{
	local string File;

	bSaveWritten = true;
	if (bWasSuccessful)
	{
		`ONLINEEVENTMGR.SaveIDToFileName(SaveSlot, File);
		default.SavedFile = File;
		default.SavedFiles.AddItem(File);
	}
	`log("save done slot=" $ SaveSlot @ "ok=" $ class'CoopFormat'.static.BoolStr(bWasSuccessful) @ "file=" $ File,, 'CoopHarness');
}

function ConcealSquad()
{
	local XComGameState_Player PlayerState;
	local UITacticalHUD TacHUD;
	local XComTacticalController Controller;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Player', PlayerState)
	{
		if (PlayerState.GetTeam() == eTeam_XCom)
		{
			break;
		}
	}
	`log("conceal: squad concealed before=" $ class'CoopFormat'.static.BoolStr(PlayerState.bSquadIsConcealed),, 'CoopHarness');
	PlayerState.SetSquadConcealment(true);
	// The HUD shows its SQUAD CONCEALED label when its concealment mode changes, as at the first turn of a concealed
	// mission; while the squad stays concealed it shows only the icon. Hide the display and realize it again.
	TacHUD = `PRES.GetTacticalHUD();
	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	TacHUD.MC.FunctionVoid("HideConcealmentHUD");
	TacHUD.ConcealmentMode = eUIConcealment_None;
	TacHUD.RealizeConcealmentStatus(Controller.GetActiveUnitStateRef().ObjectID, false, -1);
}

function RememberSlot(string Args)
{
	local array<string> Parts, NameParts;
	local string HostName;

	Parts = SplitString(Args, " ", true);
	class'CoopGuestMemory'.static.Remember(Parts[0], int(Parts[1]), int(Parts[2]));
	`log("remember: player" @ class'CoopGuestMemory'.static.SlotFor(Parts[0], int(Parts[1])) @ "with" @ Parts[0] $ ":" $ Parts[1],, 'CoopHarness');
	if (Parts.Length > 3)
	{
		NameParts = Parts;
		NameParts.Remove(0, 3);
		JoinArray(NameParts, HostName, " ");
		class'CoopGuestMemory'.static.JoinedToday(Parts[0], int(Parts[1]), HostName);
	}
}

// Loads a save by its ID (the number "@save" logged), the way UILoadGame does.
function LoadSlot(int SaveID)
{
	local array<OnlineSaveGame> Saves;
	local int i;

	`ONLINEEVENTMGR.GetSaveGames(Saves);
	for (i = 0; i < Saves.Length; i++)
	{
		if (Saves[i].SaveGames.Length > 0 && `ONLINEEVENTMGR.SaveNameToID(Saves[i].Filename) == SaveID)
		{
			LoadEntry(Saves[i]);
			return;
		}
	}
	`log("load slot=" $ SaveID @ "not found among" @ Saves.Length @ "saves",, 'CoopHarness');
}

// "@closescreen UISquadSelect": close that screen (and everything above it) wherever it is in the stack.
function CloseScreenNamed(name ClassName)
{
	local UIScreen Screen;

	foreach `SCREENSTACK.Screens(Screen)
	{
		if (Screen.IsA(ClassName))
		{
			// The loot screen (after taking a vial, a body's loot...) is only a display: the items were taken
			// when the ability ran. X2Action_Loot waits for its OK button's callback, which a bare CloseScreen
			// never calls, so press OK as a player would.
			if (UIInventoryTactical(Screen) != none)
			{
				`log("closescreen" @ Screen.Class.Name @ "with its OK button",, 'CoopHarness');
				UIInventoryTactical(Screen).AutoclickButton();
				return;
			}
			`log("closescreen" @ Screen.Class.Name,, 'CoopHarness');
			`SCREENSTACK.PopUntil(Screen);
			Screen.CloseScreen();
			return;
		}
	}
	`log("closescreen" @ ClassName @ "not open",, 'CoopHarness');
}

// "@clickui CoopJoinButton": press a button the mod added, as a mouse click would (its OnClicked delegate). The step
// waits for the button to show (StartActWait); bLast: the wait's last look, which logs that it never did.
function bool ClickUI(name ButtonName, bool bLast)
{
	local UIButton Button;

	foreach AllActors(class'UIButton', Button)
	{
		if (Button.MCName == ButtonName && Button.bIsVisible && Button.OnClickedDelegate != none)
		{
			`log("clickui" @ ButtonName,, 'CoopHarness');
			Button.OnClickedDelegate(Button);
			return true;
		}
	}
	if (bLast)
	{
		`log("clickui" @ ButtonName @ "not found",, 'CoopHarness');
	}
	return false;
}

// The co-op HUD's refreshes on this map (CoopHUDScreen.Refreshes), -1 while none refreshes: no co-op HUD, or the world is
// paused (its timers wait then).
function int HudRefreshes()
{
	local CoopHUDScreen HUD;

	if (WorldInfo.Pauser != none)
	{
		return -1;
	}
	foreach DynamicActors(class'CoopHUDScreen', HUD)
	{
		return HUD.Refreshes;
	}
	return -1;
}

// @shot, once the co-op HUD has refreshed since the step began: the turn counter, the wait box, the toasts and the
// panels take a new state at the HUD's next refresh (0.5 s timer), and shots 0.3 s after @waitshared and @tokenrequest
// showed the counter of the state before (run 20261209-163042-test_gallery[shared]-l8bn4xzo: "SHARED TURN /   / -" for
// "Players not ready", "Bob is acting" for "You're next after Bob"). Then the red screens' wait ('Shot').
function StartShot()
{
	if (HudRefreshes() < 0)
	{
		ShotNow();
		return;
	}
	StartWait('ShotHud', HudRefreshes());
	WaitLeft = SHOT_HUD_SECONDS;
}

// The shot, or the wait for the red screens it closed first (CoopContentTests @shot): true while that wait runs.
function bool ShotNow()
{
	if (!class'CoopContentTests'.static.CloseRedScreens())
	{
		class'CoopContentTests'.static.TakeShot();
		return false;
	}
	StartWait('Shot', 0);
	WaitLeft = 5.0f;
	return true;
}

// A step that acts on what an earlier step opened: it acts at the wait's first look that finds its target, and gives
// up after ACT_WAIT_SECONDS (CheckWait).
function StartActWait(name Kind, string Target)
{
	WaitText = Target;
	StartWait(Kind, 0);
	WaitLeft = ACT_WAIT_SECONDS;
}

// @lookat, @lookmarks, @lookevac: the camera Cam was added to the stack; the step waits until it has arrived.
function WaitCamera(X2Camera_LookAtLocation Cam, string What)
{
	LookCam = Cam;
	StartActWait('Camera', What);
}

// The pause menu is open and the screen with the focus, the one its keys reach (CoopPauseHook.OnRawKey). Red screens
// go first: UIScreenStack.ForceStackOrder keeps them on top. bLast: the wait's last look, which logs what holds the
// focus.
function bool PauseMenuReady(bool bLast)
{
	local UIPauseMenu Menu;
	local UIScreen Top;

	class'CoopContentTests'.static.CloseRedScreens();
	Menu = UIPauseMenu(`SCREENSTACK.GetFirstInstanceOf(class'UIPauseMenu'));
	Top = Menu != none ? Menu.Movie.Stack.GetCurrentScreen() : none;
	if (Menu != none && Menu.bIsInited && Top == Menu)
	{
		return true;
	}
	if (bLast)
	{
		`log("pausemenu: the pause menu does not hold the focus after" @ ACT_WAIT_SECONDS @ "s: open=" $ class'CoopFormat'.static.BoolStr(Menu != none)
			@ "inited=" $ class'CoopFormat'.static.BoolStr(Menu != none && Menu.bIsInited) @ "top=" $ (Top != none ? string(Top.Class.Name) : "none"),, 'CoopHarness');
	}
	return false;
}

// @geoscape, once XGStrategy is in its Headquarters state: its BeginState puts the Avenger's facility menu over every
// screen. Opened before it, the Geoscape went under that menu: a guest's @geoscape 3.7 s after its Avenger's load, 1.2 s
// before the Headquarters state (run 20261210-033600-test_squad_lend_clock-bng_uoyf, Launch-B.log:308-409: "On the
// Geoscape", then "Looking around the Avenger"), and its @scankey found the facility grid on top. That state came 5.2
// and 10.4 s after the load in the runs before. bLast: the wait's last look, which logs the state it found.
function bool GeoscapeWhenArrived(bool bLast)
{
	local XGStrategy Strategy;

	Strategy = XComHeadquartersGame(WorldInfo.Game) != none ? XComHeadquartersGame(WorldInfo.Game).GetGameCore() : none;
	if (Strategy == none || !Strategy.IsInState('Headquarters'))
	{
		if (bLast)
		{
			`log("geoscape: the Avenger has not arrived after 60 s: XGStrategy in" @ (Strategy != none ? string(Strategy.GetStateName()) : "none"),, 'CoopHarness');
		}
		return false;
	}
	if (`SCREENSTACK.GetFirstInstanceOf(class'UIStrategyMap') == none)
	{
		`HQPRES.UIEnterStrategyMap();
	}
	else
	{
		`log("geoscape: already open",, 'CoopHarness');
	}
	return true;
}

// @growhistory, once the history takes frames (CoopContentTests.HistoryTakesFrames): in a save's first seconds on the
// Avenger it takes none and keeps them pending (run 20261209-155730-test_gallery[modals]-zr4e75c_ grew 1.3 s after the
// load: 58009 frames pending, the history kept 423 KB, and the guest's join took 3 s instead of the gallery's slow one).
// A loaded co-op save hosts again at the Avenger's HUD, and an open connection refuses the growth, so the step waits for
// nothing more (run 20261209-163342-test_gallery[modals]-jqqz86cn waited for XGStrategy's Headquarters state too: the
// host hosted again 9.6 s after the load, before it). False until then; a failed growth ends the wait at once.
function bool GrowWhenLoaded()
{
	if (XComHeadquartersGame(WorldInfo.Game) == none
		|| (!`XCOMNETMANAGER.HasConnections() && !class'CoopContentTests'.static.HistoryTakesFrames()))
	{
		if (WaitLeft <= 0)
		{
			`log("growhistory: the history took no frame on this map",, 'CoopContent');
		}
		return false;
	}
	if (!`XCOMNETMANAGER.HasConnections())
	{
		`log("growhistory: the history takes frames," @ 180.0f - WaitLeft @ "s into the step",, 'CoopContent');
	}
	if (!class'CoopContentTests'.static.GrowHistory(WaitArg))
	{
		WaitLeft = 0;
		return false;
	}
	return true;
}

// @presskey, once the screens take the key: the presentation layer is ready, and for the chat key (CoopChat) no game
// screen owns the chat window's area, where CoopChat.Open drops the press (a guest's H under the mission's load screens).
// bLast: the wait's last look, which logs why it never pressed.
function bool PressKeyWhenReady(name Key, bool bLast)
{
	local XComPresentationLayerBase Pres;
	local bool bReady, bChat;

	Pres = `PRESBASE;
	bChat = GetALocalPlayerController().PlayerInput.GetBind(Key) ~= "CoopChat";
	bReady = Pres != none && Pres.IsPresentationLayerReady() && !(bChat && class'CoopChat'.default.bHidden);
	if (bReady)
	{
		class'CoopContentTests'.static.PressKey(Key);
	}
	else if (bLast)
	{
		`log("presskey" @ Key @ "not pressed after" @ ACT_WAIT_SECONDS @ "s: presentation ready=" $ class'CoopFormat'.static.BoolStr(Pres != none && Pres.IsPresentationLayerReady())
			@ "chat window hidden by a screen=" $ class'CoopFormat'.static.BoolStr(bChat && class'CoopChat'.default.bHidden),, 'CoopHarness');
	}
	return bReady;
}

// "@dialog": a dialog box with an OK button. UIScreenStack keeps it above every screen pushed after it
// (ForceStackOrder); @dialogcancel closes it.
function RaiseDialog()
{
	local TDialogueBoxData Dialog;

	Dialog.eType = eDialog_Normal;
	Dialog.strTitle = "Harness dialog";
	Dialog.strText = "A dialog box over the screens.";
	Dialog.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
	`PRESBASE.UIRaiseDialog(Dialog);
	`log("dialog: raised",, 'CoopHarness');
}

// "@pausepick Load Game": a click on the open pause menu's item with this label, disabled or not (a disabled item still
// reports clicks): the list's OnItemClicked, as a click calls it (UIPauseMenu.OnChildClicked; for the mod's "Co-op"
// item, CoopPauseHook). The step waits for the item (StartActWait); bLast: the wait's last look.
function bool PausePick(string Label, bool bLast)
{
	local UIPauseMenu Menu;
	local UIListItemString Item;
	local int i;

	Menu = UIPauseMenu(`SCREENSTACK.GetFirstInstanceOf(class'UIPauseMenu'));
	for (i = 0; Menu != none && i < Menu.List.ItemCount; i++)
	{
		Item = UIListItemString(Menu.List.GetItem(i));
		if (Item != none && Item.Text ~= Label)
		{
			`log("pausepick" @ Label @ "disabled=" $ class'CoopFormat'.static.BoolStr(Item.bDisabled),, 'CoopHarness');
			Menu.List.OnItemClicked(Menu.List, i);
			return true;
		}
	}
	if (bLast)
	{
		`log("pausepick" @ Label @ "not found",, 'CoopHarness');
	}
	return false;
}

// "@pausekey Enter Co-op": the open pause menu's item with this label selected, as the arrow keys select it
// (UIPauseMenu.SetSelected), then the key (Enter, SpaceBar or XboxTypeS_A) pressed and released as the engine sends a
// key: to the input's raw handler first (XComInputBase.RawInputListener), and to the UI as its command
// (XComInputBase.InputEvent) when the handler did not take it. The step waits until the menu holds the focus
// (PauseMenuReady) and has the item; bLast: the wait's last look.
function bool PauseKey(string Args, bool bLast)
{
	local UIPauseMenu Menu;
	local UIListItemString Item;
	local XComInputBase Input;
	local string Label;
	local name Key;
	local int i, Command;
	local bool bPress, bRelease;

	Key = name(Left(Args, InStr(Args, " ")));
	Label = Mid(Args, InStr(Args, " ") + 1);
	Command = Key == 'Enter' ? class'UIUtilities_Input'.const.FXS_KEY_ENTER
		: (Key == 'SpaceBar' ? class'UIUtilities_Input'.const.FXS_KEY_SPACEBAR : class'UIUtilities_Input'.const.FXS_BUTTON_A);
	Menu = UIPauseMenu(`SCREENSTACK.GetFirstInstanceOf(class'UIPauseMenu'));
	Input = XComInputBase(GetALocalPlayerController().PlayerInput);
	for (i = 0; Menu != none && Input != none && i < Menu.List.ItemCount; i++)
	{
		Item = UIListItemString(Menu.List.GetItem(i));
		if (Item != none && Item.Text ~= Label)
		{
			Menu.SetSelected(Menu.List, i);
			bPress = Input.RawInputListener != none
				&& Input.RawInputListener(Key, class'UIUtilities_Input'.const.FXS_ACTION_PRESS, false, false, false);
			if (!bPress)
			{
				Input.InputEvent(Command, class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
			}
			bRelease = Input.RawInputListener != none
				&& Input.RawInputListener(Key, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE, false, false, false);
			if (!bRelease)
			{
				Input.InputEvent(Command, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
			}
			`log("pausekey" @ Key @ Label @ "selected" @ i $ ": raw handler took press=" $ class'CoopFormat'.static.BoolStr(bPress) @ "release=" $ class'CoopFormat'.static.BoolStr(bRelease),, 'CoopHarness');
			return true;
		}
	}
	if (bLast)
	{
		`log("pausekey" @ Key @ Label @ "not found",, 'CoopHarness');
	}
	return false;
}

// "@inputaccept 127.0.0.1:7778": accept the open text input dialog with this text (typing it in Flash is not
// possible from script; the dialog's accept callback is what OK calls with the typed text).
function InputAccept(string Text)
{
	local UIInputDialogue Dialog;
	local delegate<UIInputDialogue.TextInputAcceptedCallback> Accepted;

	foreach AllActors(class'UIInputDialogue', Dialog)
	{
		if (Dialog.Movie != none && Dialog.Movie.Stack.IsInStack(class'UIInputDialogue'))
		{
			Accepted = Dialog.m_kData.fnCallbackAccepted;
			`log("inputaccept" @ Text @ "title=" $ Dialog.m_kData.strTitle,, 'CoopHarness');
			// what OK does: close the dialog, then the accept callback with the typed text
			Dialog.Movie.Stack.PopIncluding(Dialog);
			if (Accepted != none)
			{
				Accepted(Text);
			}
			return;
		}
	}
	`log("inputaccept: no input dialog open",, 'CoopHarness');
}

// "@inputclick 1": a mouse click on button N of the open text input dialog's NavHelp, as Flash reports it: a mouse-up
// on the clip buttonNavHelp_N (UINavigationHelp.OnMouseEvent). N counts the buttons in the order the dialog added
// them: 0 is Cancel, 1 the accept button (UIInputDialogue.InitScreen, CoopMenu.LabelInputButtons). The accept button
// takes the text from the dialog's Flash text box, as a player's click does. Logs whether a text input dialog is still
// open after the click.
function InputClick(int Index)
{
	local UIInputDialogue Dialog;
	local array<string> Args;
	local string Title;

	Dialog = UIInputDialogue(`SCREENSTACK.GetFirstInstanceOf(class'UIInputDialogue'));
	if (Dialog == none || Dialog.NavHelp == none)
	{
		`log("inputclick: no input dialog open",, 'CoopHarness');
		return;
	}
	Title = Dialog.m_kData.strTitle;
	Args.AddItem(string(Dialog.NavHelp.MCPath) $ ".buttonNavHelp_" $ Index);
	Dialog.NavHelp.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, Args);
	`log("inputclick" @ Index @ "open=" $ class'CoopFormat'.static.BoolStr(`SCREENSTACK.GetFirstInstanceOf(class'UIInputDialogue') != none)
		@ "title=" $ Title,, 'CoopHarness');
}

// Loads the newest save of this copy, e.g. from the main menu after a restart: the top entry of the game's Load
// screen, which sorts the list by time (UILoadGame: SortSavedGameListByTimestamp, newest first).
// A save's ID is no number of its own: the engine numbers the save files in the order of their names in SaveData
// (header SaveID and SaveNameToID alike), so "save_Save 103" comes before "save_Save 98", and the highest ID is the
// last name, not the newest save.
function LoadNewest(bool bTacticalOnly)
{
	local array<OnlineSaveGame> Saves;
	local SaveGameHeader Header;
	local int i, Best;

	`ONLINEEVENTMGR.GetSaveGames(Saves);
	`ONLINEEVENTMGR.SortSavedGameListByTimestamp(Saves);
	Best = -1;
	for (i = 0; i < Saves.Length; i++)
	{
		if (Saves[i].SaveGames.Length == 0)
		{
			continue;
		}
		Header = Saves[i].SaveGames[0].SaveGameHeader;
		`log("save id=" $ `ONLINEEVENTMGR.SaveNameToID(Saves[i].Filename) @ "file=" $ Saves[i].Filename
			@ "tactical=" $ class'CoopFormat'.static.BoolStr(Header.bIsTacticalSave) @ "ironman=" $ class'CoopFormat'.static.BoolStr(Header.bIsIronman)
			@ "auto=" $ class'CoopFormat'.static.BoolStr(Header.bIsAutosave) @ "turn=" $ Header.Turn @ "time=" $ Repl(Header.Time, Chr(10), " "),, 'CoopHarness');
		if (Best < 0 && (!bTacticalOnly || Header.bIsTacticalSave))
		{
			Best = i;
		}
	}
	if (Best < 0)
	{
		`log("loadnewest: no saves",, 'CoopHarness');
		return;
	}
	ClearShellLiveDelegates();
	LoadEntry(Saves[Best]);
}

// "@loadfile save_Fixture soak4": loads the save in this file of SaveData.
function LoadFile(string FileName)
{
	local array<OnlineSaveGame> Saves;
	local int i;

	`ONLINEEVENTMGR.GetSaveGames(Saves);
	for (i = 0; i < Saves.Length; i++)
	{
		if (Saves[i].SaveGames.Length > 0 && Saves[i].Filename ~= FileName)
		{
			ClearShellLiveDelegates();
			LoadEntry(Saves[i]);
			return;
		}
	}
	`log("loadfile" @ FileName @ "not found among" @ Saves.Length @ "saves",, 'CoopHarness');
}

// "@loadsaved": loads the file this process wrote last with @save (a map load in between, e.g. back on the main
// menu, keeps it). By file, not by the slot in a save's header: an older save can hold the same slot (run
// 20261129-213112-test_menu_trips loaded "save_Save 92" for slot 661). The list is read again first: the game's cached
// list misses a save made since the last read.
function LoadSaved()
{
	`ONLINEEVENTMGR.UpdateSaveGameList();
	LoadFile(default.SavedFile);
}

// "@mainmenu": the pause menu's "Exit to main menu", accepted in its dialog (UIPauseMenu.ExitGameDialogueCallback);
// it resets the history and disconnects. The next step runs on the main menu's map: the load starts within a second.
// From the Avenger the answer comes once the world has been paused for a second, as a player's does (AcceptExit).
function ExitToMainMenu()
{
	`PRESBASE.UIPauseMenu();
	if (UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')) == none)
	{
		`log("mainmenu: the pause menu did not open",, 'CoopHarness');
		return;
	}
	StartWait('MapChange', 0);
	AcceptExit();
}

// On a running Avenger the world pauses first, and CoopDeparture calls this again once the pause is over: the bot
// leaves as a player does, whose pause menu stayed open a while (an answer in the menu's first frame left the Avenger
// 0.16 s after the pause, and the Wwise callback crashed run 20261201-152400-test_player_menu).
function AcceptExit()
{
	local UIPauseMenu Menu;

	if (class'CoopDeparture'.static.Hold("the main menu (@mainmenu)", 'AcceptExit', self))
	{
		return;
	}
	Menu = UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu'));
	if (Menu == none)
	{
		`log("mainmenu: the pause menu closed before the exit",, 'CoopHarness');
		return;
	}
	`log("mainmenu: exit to the main menu accepted",, 'CoopHarness');
	Menu.ExitGameDialogueCallback('eUIAction_Accept');
}

// The ID comes from the file name right before the load, as the Load screen takes it (UILoadGame.GetSaveID). On a
// running Avenger the world pauses first, as a player's load from the pause menu does, and CoopDeparture calls
// LoadPending once the pause is over; the next step waits for the loaded map.
function LoadEntry(OnlineSaveGame Save)
{
	local int SaveID;

	if (class'CoopDeparture'.static.Hold("loading" @ Save.Filename @ "(" $ Steps[CurrentStep].Cmd $ ")", 'LoadPending', self))
	{
		PendingSave = Save;
		if (WaitKind == '')
		{
			StartWait('MapChange', 0);
		}
		return;
	}
	SaveID = `ONLINEEVENTMGR.SaveNameToID(Save.Filename);
	`log("load slot=" $ SaveID @ "file=" $ Save.Filename @ "time=" $ Repl(Save.SaveGames[0].SaveGameHeader.Time, Chr(10), " "),, 'CoopHarness');
	`ONLINEEVENTMGR.LoadGame(SaveID, LoadDone);
}

function LoadPending()
{
	LoadEntry(PendingSave);
}

// "@loadscreen", then "@loadscreenpick": what a player does on the main menu's Load screen. Logs the list in the
// order the screen shows it and accepts the entry it selects when it opens, the top one, or the entry of File. The
// screen orders by the saves' times, which have minutes only: saves made in the same minute come in any order.
function LoadScreenPick(string File)
{
	local UILoadGame Screen;
	local SaveGameHeader Header;
	local int i, Pick;

	Screen = UILoadGame(`SCREENSTACK.GetScreen(class'UILoadGame'));
	if (Screen == none || Screen.m_iCurrentSelection < 0)
	{
		`log("loadscreenpick: no Load screen open, or its list is empty" @ (Screen == none ? "" : "(" $ Screen.m_arrSaveGames.Length @ "saves)"),, 'CoopHarness');
		return;
	}
	Pick = (File == "") ? Screen.m_iCurrentSelection : INDEX_NONE;
	for (i = 0; i < Screen.m_arrSaveGames.Length; i++)
	{
		Header = Screen.m_arrSaveGames[i].SaveGames[0].SaveGameHeader;
		`log("loadscreen entry=" $ i @ "id=" $ Screen.GetSaveID(i) @ "file=" $ Screen.m_arrSaveGames[i].Filename
			@ "desc=" $ Header.PlayerSaveDesc @ "time=" $ Repl(Header.Time, Chr(10), " "),, 'CoopHarness');
		if (Pick == INDEX_NONE && Screen.m_arrSaveGames[i].Filename == File)
		{
			Pick = i;
		}
	}
	if (Pick == INDEX_NONE)
	{
		`log("loadscreenpick: no entry for file" @ File,, 'CoopHarness');
		return;
	}
	Screen.SetSelection(Pick);
	`log("loadscreen pick entry=" $ Screen.m_iCurrentSelection @ "id=" $ Screen.GetSaveID(Screen.m_iCurrentSelection)
		@ "file=" $ Screen.m_arrSaveGames[Screen.m_iCurrentSelection].Filename,, 'CoopHarness');
	ClearShellLiveDelegates();
	Screen.OnAccept();
}

// "@dialogokover N": a mouse click on the top dialog's OK or Accept button over the open Load screen, as the game gets
// it: the dialog closes (UIDialogueBox.OnAccept), and the list's row N under the cursor gets the mouse once the dialog
// is gone (UIMovie.FlashRaiseMouseEvent, FXS_L_MOUSE_IN), which selects the row (UISaveLoadGameListItem.OnMouseEvent).
// The question about the lost progress puts its Confirm button over the fourth row (N = 3). Logs the selection before
// the click and after the row got the mouse, the selected file, and the gates of the mouse event.
function DialogOkOver(int Row)
{
	local UILoadGame Screen;
	local int Before;

	Screen = UILoadGame(`SCREENSTACK.GetScreen(class'UILoadGame'));
	if (!`PRESBASE.Get2DMovie().DialogBox.ShowingDialog() || Screen == none || Row < 0 || Row >= Screen.m_arrListItems.Length)
	{
		`log("dialogokover" @ Row @ "failed: no dialog, no Load screen, or no such row",, 'CoopHarness');
		return;
	}
	Before = Screen.m_iCurrentSelection;
	`PRESBASE.Get2DMovie().DialogBox.OnAccept();
	Screen.Movie.FlashRaiseMouseEvent(string(Screen.m_arrListItems[Row].MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_IN, "");
	`log("dialogokover" @ Row @ "selection=" $ Before $ "->" $ Screen.m_iCurrentSelection
		@ "file=" $ Screen.m_arrSaveGames[Screen.m_iCurrentSelection].Filename
		@ "focused=" $ class'CoopFormat'.static.BoolStr(Screen.bIsFocused)
		@ "mouseactive=" $ class'CoopFormat'.static.BoolStr(Screen.Movie.MouseActive)
		@ "alttab=" $ class'CoopFormat'.static.BoolStr(XComPlayerController(Screen.Movie.Pres.Owner).InAltTab()),, 'CoopHarness');
}

function LoadDone(bool bWasSuccessful)
{
	`log("load read ok=" $ class'CoopFormat'.static.BoolStr(bWasSuccessful),, 'CoopHarness');
}

// "@indata": the network manager's received pieces not yet applied (InGameData), one entry per data item
// (OrderIndex): its type and piece count (TotalBunches), the pieces present and the range of their BunchOffset.
function InData()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Orders, Counts, Lows, Highs, Types, Totals;
	local int i, Idx;
	local string S;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.InGameData.Length; i++)
	{
		Idx = Orders.Find(NetMgr.InGameData[i].OrderIndex);
		if (Idx == INDEX_NONE)
		{
			Idx = Orders.Length;
			Orders.AddItem(NetMgr.InGameData[i].OrderIndex);
			Types.AddItem(int(NetMgr.InGameData[i].GameDataType));
			Totals.AddItem(NetMgr.InGameData[i].TotalBunches);
			Counts.AddItem(0);
			Lows.AddItem(NetMgr.InGameData[i].BunchOffset);
			Highs.AddItem(NetMgr.InGameData[i].BunchOffset);
		}
		Counts[Idx] = Counts[Idx] + 1;
		Lows[Idx] = Min(Lows[Idx], NetMgr.InGameData[i].BunchOffset);
		Highs[Idx] = Max(Highs[Idx], NetMgr.InGameData[i].BunchOffset);
	}
	for (i = 0; i < Orders.Length && i < 12; i++)
	{
		S @= "order" @ Orders[i] @ "type" @ Types[i] $ ":" @ Counts[i] @ "of" @ Totals[i] @ "pieces, offsets" @ Lows[i] $ "-" $ Highs[i] $ ";";
	}
	`log("indata pieces=" $ NetMgr.InGameData.Length @ "items=" $ Orders.Length @ "out=" $ NetMgr.OutGameData.Length
		@ "marks=" $ class'CoopHarnessNet'.default.MarkCount @ "history=" $ class'CoopFormat'.static.BoolStr(class'CoopLink'.default.bHistorySinceJoin) $ ":" $ S,, 'CoopHarness');
}

// Follows the previous-version links (PreviousHistoryFrameIndex) of the HQ and every crew
// member from the current version back, and counts the frames that hold a version of the
// object. On a purely local history both numbers match. "short": the chain ends before the
// first version (a link names a frame without a version of the object); "bad": a link that
// does not go back in time (a version naming its own or a later frame).
function VerChain()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BaseObject Obj, Prev;
	local XComGameState Frame;
	local array<int> IDs;
	local StateObjectReference Ref;
	local int i, f, Chain, Frames, LastIndex, FirstIndex, Expected, Short, Bad, Versions, Total;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	IDs.AddItem(XComHQ.ObjectID);
	foreach XComHQ.Crew(Ref)
	{
		IDs.AddItem(Ref.ObjectID);
	}
	for (i = 0; i < IDs.Length; i++)
	{
		Obj = History.GetGameStateForObjectID(IDs[i]);
		Chain = 0;
		LastIndex = Obj.GetParentGameState().HistoryIndex;
		while (Obj != none && Chain < 5000)
		{
			Chain++;
			FirstIndex = Obj.GetParentGameState().HistoryIndex;
			Prev = Obj.GetPreviousVersion();
			if (Prev != none && Prev.GetParentGameState().HistoryIndex >= LastIndex)
			{
				Bad++;
				`log("verchain id=" $ IDs[i] @ "BAD link" @ LastIndex @ "->" @ Prev.GetParentGameState().HistoryIndex,, 'CoopHarness');
				break;
			}
			if (Prev != none)
			{
				LastIndex = Prev.GetParentGameState().HistoryIndex;
			}
			Obj = Prev;
		}
		Frames = 0;
		Expected = -1;
		for (f = 0; f < History.GetNumGameStates(); f++)
		{
			Frame = History.GetGameStateFromHistory(f, eReturnType_Reference);
			if (Frame != none && Frame.GetGameStateForObjectID(IDs[i]) != none)
			{
				Frames++;
				if (f < FirstIndex)
				{
					Expected = f; // the newest frame before the chain's end that holds a version
				}
			}
		}
		Versions += Chain;
		Total += Frames;
		if (Chain != Frames)
		{
			Short++;
			`log("verchain id=" $ IDs[i] @ "chain=" $ Chain @ "frames=" $ Frames @ "chain ends at frame" @ FirstIndex @ "previous version in frame" @ Expected
				@ "context=" $ History.GetGameStateFromHistory(FirstIndex, eReturnType_Reference).GetContext().SummaryString(),, 'CoopHarness');
		}
	}
	`log("verchain objects=" $ IDs.Length @ "versions=" $ Versions @ "framesWithVersion=" $ Total @ "short=" $ Short @ "bad=" $ Bad,, 'CoopHarness');
}

// Count frames in one tick, each +1 supply, like the bursts the game makes (e.g. three
// "Geoscape Pause" frames when leaving the Geoscape) that preceded two client crashes.
function Burst(int Count)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local int i;

	for (i = 0; i < Count; i++)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: burst" @ i);
		XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
		XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
		XComHQ.AddResource(NewGameState, 'Supplies', 1);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	`log("burst" @ Count @ "frames submitted",, 'CoopHarness');
}

static function string DateStr(TDateTime T)
{
	return T.m_iYear $ "-" $ T.m_iMonth $ "-" $ T.m_iDay $ "+" $ int(T.m_fTime) $ "s";
}

// The strategy clock in its three places (history, ruleset, Geoscape) and every research
// project's completion date. Only the history copy is shared through merge states.
function LogTime()
{
	local XComGameStateHistory History;
	local XComGameState_GameTime TimeState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersProject Project;
	local XComGameState_BaseObject Focus;
	local string Line, FocusName;
	local int i;

	History = `XCOMHISTORY;
	TimeState = XComGameState_GameTime(History.GetSingleGameStateObjectForClass(class'XComGameState_GameTime', true));
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	Line = "time history=" $ (TimeState != none ? DateStr(TimeState.CurrentTime) : "none");
	if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		Line @= "rules=" $ DateStr(`STRATEGYRULES.GameTime) @ "geoscape=" $ DateStr(`GAME.GetGeoscape().m_kDateTime)
			@ "scale=" $ `GAME.GetGeoscape().m_fTimeScale;
	}
	// every HQ project (research, facility construction, ...) with its focus and completion date
	for (i = 0; XComHQ != none && i < XComHQ.Projects.Length; i++)
	{
		Project = XComGameState_HeadquartersProject(History.GetGameStateForObjectID(XComHQ.Projects[i].ObjectID));
		if (Project != none)
		{
			Focus = History.GetGameStateForObjectID(Project.ProjectFocus.ObjectID);
			FocusName = XComGameState_Tech(Focus) != none ? string(XComGameState_Tech(Focus).GetMyTemplateName())
				: (XComGameState_FacilityXCom(Focus) != none ? string(XComGameState_FacilityXCom(Focus).GetMyTemplateName()) : string(Focus.Class.Name));
			Line @= Mid(string(Project.Class.Name), Len("XComGameState_HeadquartersProject")) $ "#" $ Project.ObjectID $ "=" $ FocusName
				$ ",done@" $ DateStr(Project.CompletionDateTime) $ ",points=" $ Project.ProjectPointsRemaining;
		}
	}
	`log(Line @ "projects=" $ (XComHQ != none ? XComHQ.Projects.Length : -1) @ "techs=" $ (XComHQ != none ? XComHQ.TechsResearched.Length : -1)
		@ "facilities=" $ (XComHQ != none ? XComHQ.Facilities.Length : -1),, 'CoopHarness');
}

function StartResearch(name TechName)
{
	local XComGameState_Tech Tech;
	local XComGameState_HeadquartersXCom XComHQ;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		if (Tech.GetMyTemplateName() == TechName)
		{
			XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
			XComHQ.SetNewResearchProject(Tech.GetReference()); // what UIChooseResearch does on confirm
			`log("research started" @ TechName @ "tech#" $ Tech.ObjectID,, 'CoopHarness');
			return;
		}
	}
	`log("research: no tech" @ TechName,, 'CoopHarness');
}

// A Chosen's first appearance opens UIChosenReveal and pauses the game until the player clicks it away
// (X2Action_RevealAIBegin waits for it); the bot clicks it away while it waits for its turn (soak-20261115:
// the host sat on it for the rest of the run).
function CloseChosenReveal()
{
	local UIScreen Reveal;

	if (`PRES == none || `PRES.ScreenStack == none)
	{
		return;
	}
	Reveal = `PRES.ScreenStack.GetScreen(class'UIChosenReveal');
	if (Reveal != none)
	{
		`log("closed UIChosenReveal (as a player would)",, 'CoopHarness');
		Reveal.CloseScreen();
	}
}

// Closes popups (alerts, reports, mission screens) down to the Geoscape or the Avenger base
// screens, as a player clicking them away. An open UIAlert also stops HQ projects from completing.
function Dismiss()
{
	local UIScreen Top;
	local string Closed;
	local int i;

	for (i = 0; i < 6; i++)
	{
		Top = `SCREENSTACK.GetCurrentScreen();
		if (Top == none || UIStrategyMap(Top) != none || UIFacilityGrid(Top) != none || UIAvengerHUD(Top) != none
			|| UIEventNotices(Top) != none)
		{
			break;
		}
		Closed @= string(Top.Class.Name);
		Top.CloseScreen();
	}
	`log("dismiss closed=" $ (Closed == "" ? "none" : Closed),, 'CoopHarness');
}

// The screen stack, top first, with edit screens and the wait dialog marked.
function LogScreens()
{
	local UIScreenStack Stack;
	local string Line;
	local int i;

	Stack = `SCREENSTACK;
	for (i = 0; i < Stack.Screens.Length; i++)
	{
		Line $= (i > 0 ? " < " : "") $ Stack.Screens[i].Class.Name $ (class'CoopEditGate'.static.IsEditScreen(Stack.Screens[i]) ? "[edit]" : "");
	}
	`log("screens" @ Line @ "baton=" $ class'CoopFormat'.static.BoolStr(class'CoopSession'.default.bHasBaton) @ "editing=" $ class'CoopFormat'.static.BoolStr(class'CoopEditGate'.static.IsEditing())
		@ "grantRequested=" $ class'CoopFormat'.static.BoolStr(class'CoopSession'.default.bGrantRequested),, 'CoopHarness');
}

// Camera state and the actual view point, so the two players' cameras can be compared by numbers.
function LogCamera()
{
	local XComHeadquartersCamera Cam;
	local vector Loc;
	local rotator Rot;

	Cam = `HQPRES.GetCamera();
	GetALocalPlayerController().GetPlayerViewPoint(Loc, Rot);
	`log("cam state=" $ Cam.GetStateName() @ "camstate=" $ (Cam.CameraState != none ? string(Cam.CameraState.Class.Name) : "none")
		@ "room=" $ Cam.CurrentRoom @ "prev=" $ Cam.PreviousRoom @ "anim=" $ Cam.AnimTime $ "/" $ Cam.TotalAnimTime
		@ "loc=" $ Loc @ "rot=" $ Rot @ "screen=" $ `SCREENSTACK.GetCurrentScreen(),, 'CoopHarness');
}

function LookAtRoom(int MapIndex)
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	`HQPRES.CAMLookAtRoom(XComHQ.GetRoom(MapIndex), 0);
}

// Tears down the facility in a room (the opposite of the GiveFacility cheat), so tests
// can build into a room on a cheat-start campaign where every room is taken. Also tests
// whether merge states carry removed objects.
function ClearRoom(int MapIndex)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local StateObjectReference FacilityRef;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Room = XComHQ.GetRoom(MapIndex);
	if (Room == none || !Room.HasFacility())
	{
		`log("clearroom" @ MapIndex @ "has no facility",, 'CoopHarness');
		return;
	}
	FacilityRef = Room.Facility;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: clear room" @ MapIndex);
	Room = XComGameState_HeadquartersRoom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersRoom', Room.ObjectID));
	Room.Facility.ObjectID = 0;
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.Facilities.RemoveItem(FacilityRef);
	NewGameState.RemoveStateObject(FacilityRef.ObjectID);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("clearroom" @ MapIndex @ "removed facility" @ FacilityRef.ObjectID,, 'CoopHarness');
	class'CoopSession'.static.RefreshAvenger(NewGameState);
}

// "index FacilityTemplate": the state changes of the GiveFacility cheat, but the room on
// screen is updated through CoopSession.RefreshAvenger, the same path the partner uses.
function BuildRoom(string Args)
{
	local array<string> Parts;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_FacilityXCom Facility;
	local X2FacilityTemplate FacilityTemplate;
	local int MapIndex;

	Parts = SplitString(Args, " ", true);
	MapIndex = int(Parts[0]);
	FacilityTemplate = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Parts[1])));
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Room = XComHQ.GetRoom(MapIndex);
	if (FacilityTemplate == none || Room == none || Room.HasFacility())
	{
		`log("buildroom" @ Args @ "not possible",, 'CoopHarness');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: build" @ Parts[1] @ "in room" @ MapIndex);
	Room = XComGameState_HeadquartersRoom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersRoom', Room.ObjectID));
	Facility = FacilityTemplate.CreateInstanceFromTemplate(NewGameState);
	Facility.Room = Room.GetReference();
	Facility.ConstructionDateTime = `STRATEGYRULES.GameTime;
	Room.Facility = Facility.GetReference();
	Room.ConstructionBlocked = false;
	Room.SpecialFeature = '';
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.Facilities.AddItem(Facility.GetReference());
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("buildroom" @ MapIndex @ "facility" @ Facility.ObjectID,, 'CoopHarness');
	class'CoopSession'.static.RefreshAvenger(NewGameState);
	class'X2StrategyGameRulesetDataStructures'.static.CheckForPowerStateChange();
	if (FacilityTemplate.OnFacilityBuiltFn != none)
	{
		FacilityTemplate.OnFacilityBuiltFn(Facility.GetReference());
	}
}

// "index FacilityTemplate": a real construction project with build time and cost, what
// UIChooseFacility does on confirm (unlike @buildroom, which places the facility at once).
function Construct(string Args)
{
	local array<string> Parts;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local X2FacilityTemplate FacilityTemplate;

	Parts = SplitString(Args, " ", true);
	FacilityTemplate = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Parts[1])));
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Room = XComHQ.GetRoom(int(Parts[0]));
	if (FacilityTemplate == none || Room == none || Room.HasFacility() || Room.UnderConstruction)
	{
		`log("construct" @ Args @ "not possible",, 'CoopHarness');
		return;
	}
	XComHQ.AddFacilityProject(Room.GetReference(), FacilityTemplate);
	`log("construct" @ Args @ "started",, 'CoopHarness');
}

// "first last": the class of every ObjectID in the range, to compare which IDs each side allocated.
function LogObjectRange(string Args)
{
	local array<string> Parts;
	local XComGameState_BaseObject Obj;
	local int ID;

	Parts = SplitString(Args, " ", true);
	for (ID = int(Parts[0]); ID <= int(Parts[1]); ID++)
	{
		Obj = `XCOMHISTORY.GetGameStateForObjectID(ID);
		`log("obj" @ ID @ (Obj == none ? "none" : string(Obj.Class.Name)),, 'CoopHarness');
	}
}

// @holdhud on the Avenger: the hold starts once the return from a mission has set its server's reopen
// (CoopLink.HostBackOnAvenger, from the game's OnPostMission, which the pause would hold too) and the player can pause
// the world; at once without a return under way.
function PollHoldHud()
{
	local PlayerController PC;
	local int Seconds;

	PC = GetALocalPlayerController();
	if (class'CoopLink'.default.bReturnPending || PC == none || PC.PlayerReplicationInfo == none)
	{
		return;
	}
	ClearTimer(nameof(PollHoldHud));
	Seconds = default.HoldHudSeconds;
	default.HoldHudSeconds = 0;
	HoldHud(Seconds);
}

// @holdhud: the world pauses for Seconds, as the pause menu's pause does, before the Avenger's HUD is up. The game's
// strategy code that brings the HUD up once the Avenger has streamed in (XGStrategy) waits; network data, the mod's
// timer (CoopLinkTimer) and this harness go on. So the server that the return from a mission reopens on a timer, and its
// guests, come before the HUD, as on a slow PC (run 20261207-193255-test_missionjoin_return-pw4843pt).
function HoldHud(int Seconds)
{
	local XComHQPresentationLayer HQPres;
	local PlayerController PC;

	PC = GetALocalPlayerController();
	HQPres = XComHQPresentationLayer(XComPlayerController(PC).Pres);
	if (XComHeadquartersGame(WorldInfo.Game) == none || (HQPres != none && HQPres.m_kAvengerHUD != none && HQPres.m_kAvengerHUD.bIsInited)
		|| WorldInfo.Pauser != none || PC.PlayerReplicationInfo == none)
	{
		`log("holdhud: not held: Avenger=" $ class'CoopFormat'.static.BoolStr(XComHeadquartersGame(WorldInfo.Game) != none) @ "HUD up="
			$ class'CoopFormat'.static.BoolStr(HQPres != none && HQPres.m_kAvengerHUD != none && HQPres.m_kAvengerHUD.bIsInited)
			@ "paused=" $ class'CoopFormat'.static.BoolStr(WorldInfo.Pauser != none),, 'CoopHarness');
		return;
	}
	WorldInfo.Pauser = PC.PlayerReplicationInfo;
	SetTimer(Seconds, false, nameof(ReleaseHud));
	`log("holdhud: the world paused for" @ Seconds @ "s before the Avenger's HUD",, 'CoopHarness');
}

function ReleaseHud()
{
	local XComHQPresentationLayer HQPres;

	WorldInfo.Pauser = none;
	HQPres = XComHQPresentationLayer(XComPlayerController(GetALocalPlayerController()).Pres);
	`log("holdhud: the world runs again; HUD up="
		$ class'CoopFormat'.static.BoolStr(HQPres != none && HQPres.m_kAvengerHUD != none && HQPres.m_kAvengerHUD.bIsInited),, 'CoopHarness');
}

// @blockonaccept: the game blocks while it plays the movie, as UIPlayMovie blocks it for a narrative movie (the host's
// 98 s movie after the first mission), and then runs the co-op tick before the engine reads the network again. Over
// Steam the guest's login came 3.7 s after the host's movie, after the host's next tick (run
// 20261130-090513-steamprobe_button). By address the login comes in the frame after the accept, and a block that waited
// for a timer came after it (run 20261206-033302-test_login_after_block-d3p3jag4: the login 0.01 s after the accept,
// before the 0.01 s timer fired), so the block runs inside the accept, after the mod's own accept delegates
// (CoopHarnessNet.OnAcceptedBlock).
function BlockForMovie()
{
	local string Movie;
	local float Start;

	Movie = class'CoopHarnessNet'.default.BlockMovie;
	class'CoopHarnessNet'.default.BlockMovie = "";
	Start = WallSeconds();
	class'XComEngine'.static.StopCurrentMovie();
	class'XComEngine'.static.PlayMovie(false, Movie);
	class'XComEngine'.static.WaitForMovie();
	class'XComEngine'.static.StopCurrentMovie();
	`log("blockonaccept: the game blocked" @ int(WallSeconds() - Start) @ "s for" @ Movie $ "; connections:"
		@ class'CoopHarnessNet'.static.ConnectionNames(),, 'CoopHarness');
	class'CoopLink'.static.Tick();
}

// "a.b.c.d port". IpNetDriverSteamworks does not parse a dotted host (it keeps only the
// first number), so the address is passed as one decimal integer. The next @waitstrategy or @waittactical waits for this
// host's join (Switched).
function Connect(string Args)
{
	local array<string> Parts;

	Parts = SplitString(Args, " ", true);
	`log("connect host=" $ Parts[0] @ "port=" $ Parts[1],, 'CoopHarness');
	default.ConnectTo = Parts[0] $ ":" $ int(Parts[1]);
	default.ConnectJoins = class'CoopHarnessNet'.default.JoinCount;
	class'CoopLink'.static.GuestConnect(Parts[0], int(Parts[1]));    // remembers the host for reconnecting
	SetTimer(0.25f, false, nameof(ForceConnect));
}

// After a @connect: SWITCH_DONE once CoopLink joins the host that step named and this process logged a PlayerJoined
// since the step (or with no @connect waiting), SWITCH_WAITS while that join is under way, SWITCH_NONE when CoopLink
// joins no host or another one (it made no attempt, or the join stopped).
static function int SwitchState()
{
	if (default.ConnectTo == "")
	{
		return SWITCH_DONE;
	}
	if ((class'CoopLink'.default.GuestHost $ ":" $ class'CoopLink'.default.GuestPort) != default.ConnectTo)
	{
		return SWITCH_NONE;
	}
	return class'CoopHarnessNet'.default.JoinCount > default.ConnectJoins ? SWITCH_DONE : SWITCH_WAITS;
}

// @waitstrategy, @waittactical (Step): false until the join of the host this copy's last @connect named has come. On the
// Avenger of the campaign the copy played before, it is not on the new host's campaign yet: B's @waitstrategy passed on
// host A's Avenger right after a @connect to host C that failed (run 20261208-205905-test_recenthosts-guzrntwd, B at
// 38.11). With no join to that host under way, the step fails at once.
function bool Switched(string Step)
{
	local int Progress;

	Progress = SwitchState();
	if (Progress == SWITCH_DONE)
	{
		if (default.ConnectTo != "")
		{
			`log(Step $ ": joined" @ default.ConnectTo @ "since its @connect",, 'CoopHarness');
			default.ConnectTo = "";
		}
		return true;
	}
	if (Progress == SWITCH_NONE)
	{
		`log(Step $ ": no join to" @ default.ConnectTo @ "is under way (CoopLink's host: \"" $ class'CoopLink'.default.GuestHost
			$ "\" port" @ class'CoopLink'.default.GuestPort $ "): the step fails",, 'CoopHarness');
		TestEvent("wait", JStr("wait", "Join") $ "," $ JStr("result", "nojoin"));
		return false;
	}
	`log(Step $ ": no join from" @ default.ConnectTo @ "since its @connect yet: this step runs again on the next map",, 'CoopHarness');
	return false;
}

// @waitstrategy: the debug campaign's start (@newcampaign) has not made its frames on this Avenger. XGStrategy makes
// them in StartingDebugCheatGame once the Avenger has streamed in (DebugStuff: DEBUG Init HQ, Items, Techs, Soldiers,
// Facilities, Remove Starting Mission, one after the other in one call): 1.4 s after the map load the host had hosted
// already, and its Avenger feed sent a line for each research and facility of the start (run
// 20261209-224843-test_avengerfeed-h8jq1xmk, Launch-A.log:238-272, 0.06 s after @hostcoop). The wait looks for the
// first of those frames, not at XGStrategy's state: 0.02 s after the map load the step found it in neither Initing nor
// StartingDebugCheatGame (run 20261209-234707-test_avengerfeed-p1eoin6c, Launch-A.log:203, the frames came 1.05 s
// later), and its Headquarters state comes 5.4 s after the load (run 20261210-000526-test_avengerfeed-3umf5j5e).
function bool CheatStartRuns()
{
	local XComGameStateHistory History;
	local XComGameStateContext_ChangeContainer Change;
	local int i;

	if (!default.bCheatStartPending)
	{
		return false;
	}
	History = `XCOMHISTORY;
	for (i = History.GetNumGameStates() - 1; i > 0; --i)
	{
		Change = XComGameStateContext_ChangeContainer(History.GetGameStateFromHistory(i).GetContext());
		if (Change != none && Change.ChangeInfo == "DEBUG Init HQ")
		{
			default.bCheatStartPending = false;
			return false;
		}
	}
	return true;
}

function ForceConnect()
{
	`log("force connection attempt result=" $ class'CoopFormat'.static.BoolStr(`XCOMNETMANAGER.ForceConnectionAttempt()),, 'CoopHarness');
}

function DumpHistory(int Count)
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local int i;

	History = `XCOMHISTORY;
	for (i = Max(0, History.GetNumGameStates() - Count); i < History.GetNumGameStates(); i++)
	{
		Frame = History.GetGameStateFromHistory(i, eReturnType_Reference);
		`log("frame" @ i @ "objects=" $ Frame.GetNumGameStateObjects() @ "context=" $ Frame.GetContext().SummaryString(),, 'CoopHarness');
	}
}

defaultproperties
{
	// steps and waits go on while the game is paused (the pause menu pauses a co-op campaign too)
	bAlwaysTick=true
}
