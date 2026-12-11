//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalRuleset.uc
//  PURPOSE: Mission handoff between machines at initiative
//           group boundaries, ported from the PvP ruleset (X2TacticalMPGameRuleset:
//           TurnPhase_MPUnitActions, TurnPhase_PlayerSync, PerformingReplay, CoopReplayMgr):
//           one machine runs the rules at a time, the others watch a replay of its frames.
//
//           Active machine, in TurnPhase_UnitActions: when initiative passes to a group run by
//           another machine (CoopTactical.IsInitiativeRemote: a guest's XCom group, or anything
//           of the host's), go to TurnPhase_CoopHandoff: record that phase in the history, send a
//           partial history, wait for "CoopHistoryAck", send "CoopSwitchTurn", start watching
//           (CoopReplayMgr.ResumeReplay -> PerformingReplay).
//           Watching machine: "CoopSwitchTurn" -> RequestPauseReplay -> StopReplay -> EndReplay ->
//           TurnPhase_UnitActions, begins the initiative the switch names (the sender skipped its
//           BeginInitiativeTurn); a guest that joined runs the base load path once first, which
//           clears bLoadingSavedGame (privatewrite).
//
//           XComEngine.ini registers it (ModClassOverrides on X2TacticalGameRuleset), and
//           XComCoopCampaign.ini sets CoopTactical.bHandoff=true. Without bHandoff (or without a connection) it
//           behaves like the base ruleset. A watching machine's HUD hides the soldier panel (CoopWatchHUD).
//           Mission entry: the host sends the mission history at its first unit actions; the
//           guest loads the map with its replay manager in replay (CoopTacticalNet), so
//           LoadTacticalGame syncs the visualizers to the newest frame as a save load does (dead units lie
//           down under the loading screen, which stays up until then), then goes to PerformingReplay, and it
//           watches from that frame.
//           Interrupt at the handoff moment: the resume picks the interrupted group's index as the base
//           load path does, and notifies the player when the interrupted group resumes. Other gaps:
//           remote commands may overtake history (the switch is sent only after the ack).
//           3-4 players: the switch names the target slot and the host counts one ack per guest. Guests
//           connect only to the host, so the host forwards a guest's frames and switch to the other guests
//           (CoopTacticalNet).
//           Shared turns (CoopTactical.SharedTurns; CONTRIBUTING "Shared turns"): the host runs every initiative
//           and lends the turn to a guest for one action at a time. TurnPhase_CoopLeaseOut hands it over without
//           the initiative's begin, TurnPhase_CoopLeaseReturn hands it back after the action; the submission gate
//           (SubmitGameStateContext and its two siblings) lets a player's action through only on the machine
//           that holds the token (CoopSharedTurn). SharedTick drives the token from a timer.
//           In both turn modes the first turn of a map the host built waits for every guest on its way to the map
//           (TurnPhase_CoopStartHold), so it begins on every machine together, and so does a later XCom turn whose begin
//           splits a squad nobody owns (CoopSquadSplit), so the split counts a guest that joined the running mission.
//---------------------------------------------------------------------------------------
class CoopTacticalRuleset extends X2TacticalGameRuleset;

var int AcksNeeded;        // partial history sent: acknowledgements still missing (host: one per connected guest)
var bool bResumeAfterHandoff;
var bool bMissionSent;     // host: the mission history went to the guests on this map
var bool bHandingOver;     // inside CoopReplayMgr.ResumeReplay: it starts playback itself
// The machine that runs an initiative begins it (BeginInitiativeTurn submits its turn-begin frames and
// starts the AI or the player's group). The machine handing over skips it and names it in "CoopSwitchTurn".
var int HandoverIndex;                 // sender: initiative index of the skipped begin
var int HandoverFlags;                 // sender: 1 = bBeginInterruptedInitiative, 2 = bResumeFromInterruptedInitiative
var int ResumeInitiativeID, ResumeIndex, ResumeFlags;   // receiver: what the switch named
var int WatchingSlot;                  // the player whose turn this machine is watching (-1 = none)
var int HandedInitiativeID;            // the initiative this machine handed over last
var int StallSeconds;                  // taking over: seconds the replay has waited on a busy visualizer
var bool bRemoteEndPending;            // host: a guest said the mission ended on its turn; its frames are on the way
var bool bRemoteEnded;                 // host: those frames are in; the replay stops for the mission end
var string RemoteTransferType;         // host: a guest's turn moved the mission on to this type ("" = none)
var array<StateObjectReference> RemoteTransferCaptured;   // its kismet's soldier lists
var array<StateObjectReference> RemoteTransferEvac;
var bool bRemoteTransfer;              // host: that turn's frames are in; the replay stops for the transfer
var string TransferType;              // guest: the type of the transfer its turn moved the mission on to (GuestTransfer)
var array<byte> TransferParams;        // guest: that transfer's "CoopTransfer" parameters (slot, type, refs), sent with the turn's frames
var int AwaitSlot;                     // host, TurnPhase_CoopAwait: the guest whose group's turn waits for it
var bool bVisibilityStale;             // a history re-read came after the visibility frames were built (OnHistoryRead)
var int StaleSinceMs;                  // when that re-read came (CoopFormat.NowMs)
var bool bLeaseResume;                 // shared turns: the next resume continues the initiative without beginning it
var int LeaseSlot, LeaseEpoch;         // host, TurnPhase_CoopLeaseOut: the guest the token goes to, and its grant
var int SubmitDepth;                   // submissions running inside one another (the gate looks only at the outermost)
var XComGameStateContext_Ability PendingContext;   // shared turns: the action this machine's player confirmed without the token
var bool bPendingLatent;               // it came through LatentSubmitGameStateContext
var int GateStops;                     // shared turns: submissions the gate kept or refused (CoopTacticalController.SharedMove)
var array<X2Action> TimedOutLogged;    // visualization actions whose time-out this machine logged (LogTimedOutActions)
var bool bStartLooked;                 // host: this map's first unit actions decided on the start hold (StartHolds)
var int StartHold;                     // host: what the last round's start hold waited for (StartHoldKind)
var array<string> StartHoldWhy;        // host, TurnPhase_CoopStartHold: why each guest slot held the turn at the last look ("" = it did not)
var float StartHoldAt;                 // host: when that hold began (CoopLink.Now)

const HOLD_NONE = 0;
const HOLD_FIRST_TURN = 1;             // the first turn of a map the host built
const HOLD_SQUAD_SPLIT = 2;            // an XCom turn whose begin splits a squad nobody owns

// This machine plays an XCom initiative right now (its player's turn): for CoopPresence. With shared turns: this
// machine holds the token.
function bool LocalPlaysXComTurn()
{
	local XComGameState_BaseObject Entry;
	local XComGameState_AIGroup Group;
	local XComGameState_Player Player;

	if (!IsInState('TurnPhase_UnitActions') || CachedUnitActionInitiativeRef.ObjectID <= 0)
	{
		return false;
	}
	if (class'CoopTactical'.static.SharedTurns())
	{
		return class'CoopSharedTurn'.static.LocalHolds(self);
	}
	Entry = CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID);
	Group = XComGameState_AIGroup(Entry);
	Player = XComGameState_Player(Entry);
	if (!((Group != none && Group.TeamName == eTeam_XCom) || (Player != none && Player.TeamFlag == eTeam_XCom)))
	{
		return false;
	}
	return class'CoopTactical'.static.ControllerOfInitiative(Entry) == class'CoopRole'.static.LocalSlot();
}

static function bool HandoffActive()
{
	return class'CoopTactical'.default.bHandoff && class'CoopRole'.static.CoopActive() && `XCOMNETMANAGER.HasConnections();
}

function CoopReplayMgr CoopReplay()
{
	local XComTacticalGRI GRI;

	GRI = XComTacticalGRI(WorldInfo.GRI);
	if (CoopReplayMgr(GRI.ReplayMgr) == none)
	{
		GRI.ReplayMgr = Spawn(class'CoopReplayMgr', GRI);
		`log("replay manager replaced by CoopReplayMgr",, 'CoopHandoff');
	}
	return CoopReplayMgr(GRI.ReplayMgr);
}

// The history index the screen shows while this machine watches another machine's turn (-1: it does not watch)
function int ShownFrame()
{
	return (IsInState('PerformingReplay') && CoopReplay().bInReplay) ? CoopReplay().CurrentHistoryFrame : -1;
}

// Restart Mission (UIScreenListener_CoopPauseMenu), before the restart. While this machine watches another player's turn,
// the replay holds the history's current index at the frame it shows (XComMPReplayMgr.StartReplay,
// XComReplayMgr.StepReplayForward); only its StopReplay sets it back to -1. RestartLevel cuts the history back to the
// mission's start state and keeps that index (XCom2.exe ObliterateGameStatesFromHistory, 0x140ccfd40, never writes it).
// The rebuilt map's LoadTacticalGame then syncs its visualizers to GetGameStateFromHistory(-1), which turns -1 into that
// index after its bounds check and reads a frame past the end of the cut history (0x140cb44e4): in the live game of
// 2026-12-05 (restart at 389.28 while the host watched player 1) the rebuilt mission's kismet counted 0 XCOM units, every
// initiative was passed over and each autosave said turn 0. Drop the index first, as StopReplay does.
function LeaveReplayForRestart()
{
	`log("Restart Mission: history index" @ CachedHistory.GetCurrentHistoryIndex() @ "of" @ (CachedHistory.GetNumGameStates() - 1)
		@ "set back to the newest frame; watching=" $ class'CoopFormat'.static.BoolStr(ShownFrame() >= 0),, 'CoopHandoff');
	CachedHistory.SetCurrentHistoryIndex(-1);
}

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	if (HandoffActive() || class'CoopTactical'.default.bEnterMissionWatching)
	{
		class'CoopTacticalNet'.static.Init();
		CoopReplay();
	}
	if (class'CoopTactical'.default.bEnterMissionWatching)
	{
		// LoadTacticalGame goes to PerformingReplay while the replay manager is in replay
		CoopReplay().SetInReplay(true);
		`log("entering the mission as a watcher",, 'CoopHandoff');
	}
	if (class'CoopRole'.static.CoopActive())
	{
		StartCoopTimers("the mission starts as a co-op one");
	}
	else
	{
		`log("co-op timers not started: no co-op campaign at the map's start (a first mission that becomes one starts them then)",, 'CoopTactical');
	}
}

// The shared-turn token and the hang log run from these timers, in a mission that starts as a co-op one or becomes one
// (CoopLink.HostFirstMission). Without them a shared turn never hands the token out (v0.2.8 candidate, fd4f158).
function StartCoopTimers(string Why)
{
	class'CoopSharedTurn'.static.Init();
	class'CoopSharedTurn'.static.Reset();
	class'CoopTurnBanner'.static.ForgetShown();
	SetTimer(0.1f, true, nameof(SharedTick));
	SetTimer(1.0f, true, nameof(LogTimedOutActions));
	ListenForActionEnds();
	`log("co-op timers started (shared-turn token, hang log):" @ Why $ "; turn mode" @ class'CoopTactical'.static.TurnModeName(),, 'CoopTactical');
}

// Every visualization action's end ('X2Action_Completed', X2Action.CompleteAction), for OnActionCompleted. Each second
// LogTimedOutActions registers it again if the event manager lost it: a received history drops other listeners
// (CoopListenerRepair).
function ListenForActionEnds()
{
	local Object ThisObj;

	ThisObj = self;
	if (`XEVENTMGR.IsRegistered(ThisObj, 'X2Action_Completed', ELD_Immediate, OnActionCompleted))
	{
		return;
	}
	`XEVENTMGR.RegisterForEvent(ThisObj, 'X2Action_Completed', OnActionCompleted, ELD_Immediate);
	`log("listening for visualization actions that end at their time-out",, 'CoopTactical');
}

// A visualization action that ends past its time-out and that this machine has not logged (TimedOutLogged). With red
// screens off, as Steam starts players' games (-noRedScreens) or with [XComGame.RedScreenManager] bDisabled=True, the
// engine ends a running action in the frame its ExecutingTime reaches TimeoutSeconds: X2Action.UpdateExecutingTime
// (XCom2.exe +0xe06ab0) calls IsTimedOutNativeHook and, with red screens off or the action in immediate mode, an event
// with no parameters, where red screens on log "detected a time out" and let the action run on. LogTimedOutActions then
// never sees the action running, and its cameras stay on the camera stack: the end stops the action's state code before
// the line that removes them. A camera with no end of its own (the hidden-movement indicator's X2Camera_LookAtActor)
// then outranks the camera of the next look, which waits out its own time-out (runs
// 20261209-115904-test_shared_show_stall-41l_m1_2 and 20261209-123700-test_shared_show_stall-sbnvk3ss: the hung
// action's camera stayed, and the next look took 10.5 s; the moves after it showed in 1.5 s, and those runs had no
// second look). Logs the action and the camera stack, then takes the action's
// cameras off as FinishTimedOutActions does. An action in immediate mode (ForceImmediateTimeout) reads as timed out from
// its start and is left alone.
function EventListenerReturn OnActionCompleted(Object EventData, Object EventSource, XComGameState GameState, Name EventID, Object CallbackData)
{
	local X2Action Action;

	Action = X2Action(EventSource);
	if (Action == none || !Action.IsTimedOut() || Action.IsImmediateMode() || TimedOutLogged.Find(Action) != INDEX_NONE)
	{
		return ELR_NoInterrupt;
	}
	TimedOutLogged.AddItem(Action);
	`log("visualization action ended at its time-out:" @ Action.Class.Name @ Action.Name @ "on frame" @ Action.CurrentHistoryIndex
		@ "after" @ int(Action.ExecutingTime) @ "s state=" $ GetStateName() $ HoldDetails(Action) $ "; its cameras come off the stack",, 'CoopTactical');
	LogCameras("a visualization action ended at its time-out");
	Action.HandleNewUnitSelection();
	return ELR_NoInterrupt;
}

// A visualization action that times out ("detected a time out, which will likely result in a hang") is logged once, with
// the cameras that can hold it: an action that waits for its camera to arrive or to run its time waits for good while a
// camera of a higher priority stays on top of the camera stack (X2CameraStack.UpdateCameras updates only the active
// camera and those marked UpdateWhenInactive).
function LogTimedOutActions()
{
	local X2Action Action;
	local bool bFound;

	ListenForActionEnds();
	foreach AllActors(class'X2Action', Action)
	{
		if (!Action.IsInState('Executing') || !Action.IsTimedOut() || TimedOutLogged.Find(Action) != INDEX_NONE)
		{
			continue;
		}
		TimedOutLogged.AddItem(Action);
		bFound = true;
		`log("visualization action timed out:" @ Action.Name @ "on frame" @ Action.CurrentHistoryIndex @ "state=" $ GetStateName()
			@ "newunit=" $ class'CoopFormat'.static.BoolStr(Action.bNewUnitSelected) $ HoldDetails(Action),, 'CoopTactical');
	}
	if (bFound)
	{
		LogCameras("a visualization action timed out");
	}
}

// What can hold an action: a look's camera, with its priority and whether it is in the stack, or a matinee action's
// matinees and whether each plays.
static function string HoldDetails(X2Action Action)
{
	local X2Action_CameraLookAt LookAt;
	local X2Action_PlayMatinee Matinee;
	local SeqAct_Interp Interp;
	local string Extra;

	LookAt = X2Action_CameraLookAt(Action);
	if (LookAt != none)
	{
		Extra = " camera=" $ ((LookAt.GetCamera() != none) ? (LookAt.GetCamera().Name @ "priority=" $ int(LookAt.GetCamera().Priority)
			@ "instack=" $ class'CoopFormat'.static.BoolStr(`CAMERASTACK.IsCameraInStack(LookAt.GetCamera()))) : "none");
	}
	Matinee = X2Action_PlayMatinee(Action);
	if (Matinee != none)
	{
		Extra = " matinees=" $ Matinee.Matinees.Length;
		foreach Matinee.Matinees(Interp)
		{
			Extra @= Interp.Name $ ":playing=" $ class'CoopFormat'.static.BoolStr(Interp.bIsPlaying);
		}
	}
	return Extra;
}

// The camera stack, bottom to top (X2CameraStack logs it), and every unit's targeting camera.
function LogCameras(string Why)
{
	local XGUnit Unit;
	local XGPlayer AIPlayer;
	local int Count;

	`log("cameras (" $ Why $ "): the stack follows as ScriptLog lines",, 'CoopTactical');
	`CAMERASTACK.DEBUGPrintCameraStack();
	foreach AllActors(class'XGUnit', Unit)
	{
		if (Unit.TargetingCamera != none)
		{
			Count++;
			`log("targeting camera of unit" @ Unit.ObjectID $ ":" @ Unit.TargetingCamera.Name @ "priority=" $ int(Unit.TargetingCamera.Priority)
				@ "instack=" $ class'CoopFormat'.static.BoolStr(`CAMERASTACK.IsCameraInStack(Unit.TargetingCamera)),, 'CoopTactical');
		}
	}
	`log("targeting cameras:" @ Count,, 'CoopTactical');
	if (XGBattle_SP(`BATTLE) != none)
	{
		AIPlayer = XGBattle_SP(`BATTLE).GetAIPlayer();
	}
	if (AIPlayer != none && AIPlayer.AssociatedCamera != none)
	{
		`log("AI player camera:" @ AIPlayer.AssociatedCamera.Name @ "instack=" $ class'CoopFormat'.static.BoolStr(`CAMERASTACK.IsCameraInStack(AIPlayer.AssociatedCamera)),, 'CoopTactical');
	}
}

// Shared turns: the token's host side (queue, sync, grants, the turn's end), the holder's return of the token, and a
// watcher's look-only input and "CoopShown" answers (CoopSharedTurn).
function SharedTick()
{
	if (!class'CoopTactical'.static.SharedTurns())
	{
		return;
	}
	if (class'CoopRole'.static.IsHost())
	{
		if (IsInState('TurnPhase_UnitActions'))
		{
			class'CoopSharedTurn'.static.HostTick(self);
		}
		else if (IsInState('PerformingReplay'))
		{
			class'CoopSharedTurn'.static.HostWatchTick(self);
		}
	}
	else if (IsInState('TurnPhase_UnitActions'))
	{
		class'CoopSharedTurn'.static.HolderTick(self);
	}
	class'CoopSharedTurn'.static.WatcherTick(self);
}

// The unit-actions loop waits for the next decision: the last action and everything it set off (reaction fire, reveals,
// the AI's scamper) are submitted and shown.
function bool AtDecisionPoint()
{
	return DecisionWait() == '';
}

// What keeps the unit-actions loop from its next decision ('' at one; WhereWaiting describes it). A scamper the game
// queued while the XCOM squad stays concealed waits until that concealment breaks
// (X2AIBTBehaviorTree.bWaitingOnSquadConcealment), and the game lets the player act meanwhile: an attack that keeps the
// squad's concealment alerts its target's group, as a Reaper's shot from Shadow does when the Shadow holds
// (XComGameState_Unit.OnAbilityActivated rolls the concealment before the alert queues the scamper; run
// 20261202-032642-test_shared_camera-wdvkwlzl).
function name DecisionWait()
{
	local X2AIBTBehaviorTree Trees;

	if (!IsInState('TurnPhase_UnitActions'))
	{
		return 'State';
	}
	if (BeginBlockWaitingLocation != "TurnPhase_UnitActions: Available Actions")
	{
		return 'Step';
	}
	if (!bWaitingForNewStates)
	{
		return 'NoDecisionAsked';
	}
	if (BuildingLatentGameState || IsDoingLatentSubmission())
	{
		return 'LatentSubmission';
	}
	if (WaitingForVisualizer())
	{
		return 'Visualizer';
	}
	Trees = `BEHAVIORTREEMGR;
	if (!Trees.IsReady() || (Trees.ActiveBTQueue.Length > 0
		&& !(Trees.bWaitingOnSquadConcealment && Trees.ActiveQueueID <= 0 && Trees.XComPlayerIsConcealed())))
	{
		return 'BehaviorTrees';
	}
	return '';
}

// Shared turns: a player's action goes through only on the machine that holds the token, for a soldier that machine's
// player moves (CoopSharedTurn.MayCommit; CONTRIBUTING "Shared turns", 5). What the game starts by itself passes:
// abilities without a player-input trigger (reaction fire, effects), the choices of the AI for the unit its behaviour
// tree runs or queues (a panicked soldier's), and every submission made while another one builds or a latent one runs.
function bool SharedGate(XComGameStateContext Context, optional bool bLatent)
{
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Unit Unit;
	local XComGameState_Ability Ability;
	local XGUnit Visualizer;

	AbilityContext = XComGameStateContext_Ability(Context);
	if (AbilityContext == none || SubmitDepth > 0 || Context.bNetworkAdded || BuildingLatentGameState || IsDoingLatentSubmission()
		|| !class'CoopTactical'.static.SharedTurns())
	{
		return true;
	}
	Unit = XComGameState_Unit(CachedHistory.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
	Ability = XComGameState_Ability(CachedHistory.GetGameStateForObjectID(AbilityContext.InputContext.AbilityRef.ObjectID));
	if (Unit == none || Unit.GetTeam() != eTeam_XCom || Ability == none || !IsPlayerInput(Ability.GetMyTemplate())
		|| `BEHAVIORTREEMGR.ActiveObjectID == Unit.ObjectID || `BEHAVIORTREEMGR.ActiveBTQueue.Find('ObjectID', Unit.ObjectID) != INDEX_NONE)
	{
		return true;
	}
	if (class'CoopSharedTurn'.static.MayCommit(AbilityContext, Unit, self, bLatent))
	{
		return true;
	}
	GateStops++;
	// The HUD's confirm commits its targeting before this submission, and leaves the shooter's targeting camera on the
	// camera stack and the shooter aiming for the shot's visualization to end (X2TargetingMethod_OverTheShoulder.Committed,
	// X2Action_RemoveTargetingCamera, X2Action_EnterCover). A kept or refused action has no visualization now: its camera
	// would stay on top of the stack, and the look-at cameras of every later visualization would wait under it for good
	// (X2CameraStack updates only its active camera).
	Visualizer = XGUnit(Unit.GetVisualizer());
	if (Visualizer != none)
	{
		class'X2Action_RemoveTargetingCamera'.static.RemoveTargetingCamera(Visualizer);
		Visualizer.IdleStateMachine.bTargeting = false;
	}
	return false;
}

static function bool IsPlayerInput(X2AbilityTemplate Template)
{
	local X2AbilityTrigger Trigger;

	if (Template == none)
	{
		return false;
	}
	foreach Template.AbilityTriggers(Trigger)
	{
		if (X2AbilityTrigger_PlayerInput(Trigger) != none)
		{
			return true;
		}
	}
	return false;
}

simulated event bool SubmitGameStateContext(XComGameStateContext Context, bool bAISpawningCode = false)
{
	local bool bResult;

	if (!SharedGate(Context))
	{
		return false;
	}
	SubmitDepth++;
	bResult = super.SubmitGameStateContext(Context, bAISpawningCode);
	SubmitDepth--;
	return bResult;
}

simulated event bool SubmitGameStateContexts(array<XComGameStateContext> Contexts, bool bAISpawningCode = false, bool bGroupVisualizations = false)
{
	local XComGameStateContext Context;
	local bool bResult;

	foreach Contexts(Context)
	{
		if (!SharedGate(Context))
		{
			return false;
		}
	}
	SubmitDepth++;
	bResult = super.SubmitGameStateContexts(Contexts, bAISpawningCode, bGroupVisualizations);
	SubmitDepth--;
	return bResult;
}

// A frame that makes an AI group pending to scamper carries the group's reveal data (CoopTactical.CarryRevealData).
simulated function bool SubmitGameStates(array<XComGameState> NewStates)
{
	local XComGameState NewState;

	if (class'CoopRole'.static.CoopActive())
	{
		foreach NewStates(NewState)
		{
			class'CoopTactical'.static.CarryRevealData(NewState);
		}
	}
	return super.SubmitGameStates(NewStates);
}

// The HUD's confirm submits latently; a refused one calls back with no state, as a failed submission does.
function LatentSubmitGameStateContext(XComGameStateContext_Ability NewContext, optional delegate<LatentSubmitGameStateContextCallbackFn> CompletionCallback)
{
	if (!SharedGate(NewContext, true))
	{
		if (CompletionCallback != none)
		{
			CompletionCallback(none);
		}
		return;
	}
	super.LatentSubmitGameStateContext(NewContext, CompletionCallback);
}

// True while the ruleset builds or runs a latent submission: an action's event chain is not complete yet.
function bool SubmittingNow()
{
	return BuildingLatentGameState || IsDoingLatentSubmission();
}

// Host, CoopSharedTurn: the token goes to guest Slot, and the turn with it (TurnPhase_CoopLeaseOut).
function LeaseOut(int Slot, int Epoch)
{
	LeaseSlot = Slot;
	LeaseEpoch = Epoch;
	GotoState('TurnPhase_CoopLeaseOut');
}

// Host, CoopSharedTurn: the turn comes back from the guest that held the token; the initiative goes on here.
function TakeLeaseBack(string Why)
{
	`log(Why $ ": the host runs initiative" @ HandedInitiativeID @ "again",, 'CoopHandoff');
	WatchingSlot = -1;
	ResumeInitiativeID = HandedInitiativeID;
	ResumeIndex = HandoverIndex;
	ResumeFlags = 0;
	bLeaseResume = true;
	CoopReplay().RequestPauseReplay();    // -> EndReplay -> TurnPhase_UnitActions (resume)
	WatchTakeover();
}

// Guest, "CoopTokenGrant": this machine runs the initiative for one action.
function TakeLease(int InitiativeID, int Index)
{
	ResumeInitiativeID = InitiativeID;
	ResumeIndex = Index;
	ResumeFlags = 0;
	bLeaseResume = true;
	WatchingSlot = -1;
	CoopReplay().RequestPauseReplay();    // -> EndReplay -> TurnPhase_UnitActions (resume)
	WatchTakeover();
}

// Guest, CoopSharedTurn: the token goes back to the host (TurnPhase_CoopLeaseReturn).
function ReturnLease(string Why)
{
	class'CoopSharedTurn'.default.LeaseEnd = Why;
	GotoState('TurnPhase_CoopLeaseReturn');
}

// With a co-op connection open the engine counts as multiplayer, and the base skips every ability not
// flagged for multiplayer: units created during a co-op mission (reinforcements, units from the Avenger,
// possessed units) would miss abilities. A co-op campaign mission is single-player content, so the
// multiplayer filter is not applied. (Units of the start state are set up while the host has no connection,
// CoopLink.) Same as the base otherwise.
static simulated function InitializeUnitAbilities(XComGameState NewGameState, XComGameState_Unit NewUnit)
{
	local XComGameState_Player kPlayer;
	local int i;
	local array<AbilitySetupData> AbilityData;
	local X2AbilityTemplate AbilityTemplate;

	if (!class'CoopRole'.static.CoopActive())
	{
		super.InitializeUnitAbilities(NewGameState, NewUnit);
		return;
	}
	kPlayer = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(NewUnit.ControllingPlayer.ObjectID));
	AbilityData = NewUnit.GatherUnitAbilitiesForInit(NewGameState, kPlayer);
	for (i = 0; i < AbilityData.Length; ++i)
	{
		AbilityTemplate = AbilityData[i].Template;
		if (!AbilityTemplate.IsTemplateAvailableToAnyArea(AbilityTemplate.BITFIELD_GAMEAREA_Tactical))
		{
			`log("InitializeUnitAbilities: ability" @ AbilityTemplate.DataName @ "is not available in tactical",, 'CoopTactical');
		}
		else
		{
			InitAbilityForUnit(AbilityTemplate, NewUnit, NewGameState, AbilityData[i].SourceWeaponRef, AbilityData[i].SourceAmmoRef);
		}
	}
}

// Debug: the current state, where its state code waits (BeginBlockWaitingLocation is protected), and in unit actions
// what else keeps it from the next decision (DecisionWait).
function string WhereWaiting()
{
	local X2AIBTBehaviorTree Trees;
	local string Where;
	local name Wait;

	Where = GetStateName() $ ":" @ BeginBlockWaitingLocation;
	Wait = DecisionWait();
	if (Wait == 'BehaviorTrees')
	{
		Trees = `BEHAVIORTREEMGR;
		return Where @ "(waits for behaviour trees: running unit" @ Trees.ActiveObjectID @ "queued" @ Trees.ActiveBTQueue.Length
			@ "concealment wait=" $ class'CoopFormat'.static.BoolStr(Trees.bWaitingOnSquadConcealment) $ ")";
	}
	return (Wait == 'NoDecisionAsked' || Wait == 'LatentSubmission' || Wait == 'Visualizer') ? Where @ "(waits for" @ Wait $ ")" : Where;
}

// Watching: this machine runs no behaviour tree on the frames it receives. Scampers it queued that still wait for the
// squad's concealment to break go with the turn: the machine that runs it next queues them again (QueuePendingScampers).
function DropQueuedBehaviorTrees()
{
	local X2AIBTBehaviorTree Trees;

	Trees = `BEHAVIORTREEMGR;
	if (Trees.ActiveBTQueue.Length > 0)
	{
		`log("watching: dropped" @ Trees.ActiveBTQueue.Length @ "queued behaviour trees (running unit" @ Trees.ActiveObjectID
			$ ", concealment wait=" $ class'CoopFormat'.static.BoolStr(Trees.bWaitingOnSquadConcealment) $ ")",, 'CoopHandoff');
		Trees.ClearQueue();
		Trees.bWaitingOnSquadConcealment = false;
	}
}

// Taking the turn: each group told to scamper that has not scampered yet (XComGameState_AIGroup.bPendingScamper, which
// its reveal clears) queues its scamper here, as XGAIPlayer.QueueScamperBehavior does on the machine that alerts it,
// where it waits for the squad's concealment to break. A unit's native CanScamper, which QueueScamperBehavior asks
// first, passes no unit on the host. Each member that passes the group's own scamper test (XComGameState_AIGroup.CanScamper:
// alive, not incapacitated, bTriggerRevealAI, not panicked, not burrowed, not player-controlled) queues its scamper's
// behaviour tree directly.
function QueuePendingScampers()
{
	local X2AIBTBehaviorTree Trees;
	local XComGameState_AIGroup Group;
	local XComGameState_Unit Unit, AlertSource;
	local StateObjectReference Ref;
	local string Queued, Skipped;
	local bool bQueued;

	Trees = `BEHAVIORTREEMGR;
	foreach CachedHistory.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		if (!Group.bPendingScamper || class'CoopTactical'.static.PendingAtXComTurnBegin(Group))
		{
			continue;
		}
		AlertSource = XComGameState_Unit(CachedHistory.GetGameStateForObjectID(Group.RevealInstigatorUnitObjectID));
		Queued = "";
		Skipped = "";
		foreach Group.m_arrMembers(Ref)
		{
			Unit = XComGameState_Unit(CachedHistory.GetGameStateForObjectID(Ref.ObjectID));
			if (Unit == none || !Unit.IsAlive() || Unit.IsIncapacitated() || !Unit.bTriggerRevealAI || Unit.IsPanicked()
				|| Unit.IsUnitAffectedByEffectName(class'X2AbilityTemplateManager'.default.PanickedName)
				|| Unit.IsUnitAffectedByEffectName(class'X2AbilityTemplateManager'.default.BurrowedName)
				|| Unit.IsPlayerControlled() || Trees.IsQueued(Unit.ObjectID))
			{
				Skipped @= string(Ref.ObjectID);
				continue;
			}
			if (AlertSource != none && AlertSource.GetTeam() == eTeam_XCom && Trees.XComPlayerIsConcealed()
				&& Unit.GetTeam() != eTeam_TheLost && !Unit.IsChosen())
			{
				Trees.bWaitingOnSquadConcealment = true;
			}
			Trees.QueueBehaviorTreeRun(Unit, Unit.GetMyTemplate().strScamperBT, Unit.GetNumScamperActionPoints(),
				CachedHistory.GetCurrentHistoryIndex() + 1, true, Queued == "", Group.SurprisedScamperUnitIDs.Find(Unit.ObjectID) != INDEX_NONE);
			Queued @= string(Unit.ObjectID);
			bQueued = true;
		}
		`log("pending scamper of group" @ Group.ObjectID @ "(alerted by unit" @ Group.RevealInstigatorUnitObjectID $ "): queued units ["
			$ Queued $ " ], left out [" $ Skipped $ " ], concealment wait=" $ class'CoopFormat'.static.BoolStr(Trees.bWaitingOnSquadConcealment),, 'CoopHandoff');
	}
	if (bQueued)
	{
		Trees.TryUpdateBTQueue();
	}
}

// "CoopHistoryAck" from Slot (-1: an ack without its sender's slot).
function OnHistoryAck(int Slot)
{
	AcksNeeded = Max(0, AcksNeeded - 1);
	if (class'CoopTactical'.static.SharedTurns() && class'CoopRole'.static.IsHost())
	{
		class'CoopSharedTurn'.static.TakeSyncAck(Slot);
	}
}

// Host: a guest's connection closed (CoopRole). If it was that guest's turn, nobody would send the turn back. The guest's
// actions of this turn never arrived (frames travel at the end of a turn), so the turn starts again from the hand-over:
// on that guest's machine once it is back (CoopDropWait waits for it), or here when the host takes its soldiers over.
function OnGuestDisconnected(int Slot)
{
	if (class'CoopTactical'.static.SharedTurns() && class'CoopRole'.static.IsHost())
	{
		class'CoopSharedTurn'.static.OnGuestGone(self, Slot);
		return;
	}
	if (IsInState('TurnPhase_CoopHandoff'))
	{
		AcksNeeded = Max(0, AcksNeeded - 1);    // its acknowledgement will not come; the target is re-checked
		`log("player" @ Slot @ "left while a turn was being handed over",, 'CoopHandoff');
		return;
	}
	if (IsInState('PerformingReplay') && WatchingSlot == Slot && class'CoopRole'.static.IsHost())
	{
		if (class'CoopDropWait'.static.IsAwaited(Slot))
		{
			`log("player" @ Slot @ "left during its turn: the turn waits for it and starts again from the hand-over (initiative"
				@ HandedInitiativeID $ "); no time limit: it waits until the player is back or the host presses Take over now",, 'CoopHandoff');
			return;
		}
		TakeTurnBack("player" @ Slot @ "left during its turn");
	}
}

// Host: the turn this machine watches goes to the host's player: the host begins it again from the hand-over.
function TakeTurnBack(string Why)
{
	`log(Why $ ": the host takes over initiative" @ HandedInitiativeID,, 'CoopHandoff');
	WatchingSlot = -1;
	ResumeInitiativeID = HandedInitiativeID;
	ResumeIndex = HandoverIndex;
	ResumeFlags = HandoverFlags;
	CoopReplay().RequestPauseReplay();    // -> EndReplay -> TurnPhase_UnitActions (resume)
	WatchTakeover();
}

// Host (CoopDropWait): the wait for a guest ended. If the host watches that guest's turn, the guest plays it again from the
// hand-over (it is back) or the host does (it took over). TurnPhase_CoopAwait sees the end by itself.
// Shared turns hand no turn over: a guest that left holding the token lost it at once (CoopSharedTurn.OnGuestGone), so
// the host watches this guest only for a token it granted after the guest came back. A switch sent then made the guest
// take a turn of its own when it gave the token back (run 20261210-022934-test_shared_start_guest_drops-_ue4t28v).
function OnDropWaitEnded(int Slot)
{
	if (!IsInState('PerformingReplay') || WatchingSlot != Slot || !class'CoopRole'.static.IsHost()
		|| class'CoopTactical'.static.SharedTurns())
	{
		return;
	}
	if (!class'CoopDropWait'.static.GuestPlays(Slot))
	{
		TakeTurnBack("player" @ Slot @ "is away");
		return;
	}
	class'CoopDropWait'.static.Note(class'CoopDropWait'.const.NOTE_TURN_RESTARTS, Slot);
	class'CoopTacticalKismet'.static.Send();    // ahead of the switch: the receiver begins its turn with it
	class'CoopTacticalNet'.static.SendSwitchTurn(Slot, HandedInitiativeID, HandoverIndex, HandoverFlags);
	`log("player" @ Slot @ "is back: its turn starts again from the hand-over; switch sent again for initiative" @ HandedInitiativeID,, 'CoopHandoff');
}

// "CoopSwitchTurn"(sender, slot, initiative, index, flags): only the machine playing that slot takes over and
// begins that initiative; the others keep watching.
function OnSwitchTurn(int TargetSlot, int InitiativeID, int Index, int Flags)
{
	if (TargetSlot != class'CoopRole'.static.LocalSlot())
	{
		`log("switch turn for player" @ TargetSlot @ "(not us): still watching",, 'CoopHandoff');
		return;
	}
	ResumeInitiativeID = InitiativeID;
	ResumeIndex = Index;
	ResumeFlags = Flags;
	WatchingSlot = -1;
	`log("switch turn received: taking over initiative" @ InitiativeID @ "index" @ Index @ "flags" @ Flags,, 'CoopHandoff');
	CoopReplay().RequestPauseReplay();
	WatchTakeover();
}

// The replay stops for a takeover only once the visualizer is idle (XComMPReplayMgr.PlayingReplay.Tick).
// An X2Action that never finishes keeps it busy for good: an AI reveal timed out on a watching guest after
// its soldiers had been mind-controlled into the alien group and freed, and the guest never got its turn
// (run mcall-20261113-201051; the game's redscreen: "detected a time out, which will likely result in a
// hang"). Once the game itself marks an action as timed out, finish it (FinishTimedOutActions), so the turn can start.
function WatchTakeover()
{
	StallSeconds = 0;
	SetTimer(1.0f, true, nameof(CheckTakeoverStall));
}

function CheckTakeoverStall()
{
	local string Names;
	local int Finished;

	if (!IsInState('PerformingReplay'))
	{
		ClearTimer(nameof(CheckTakeoverStall));
		return;
	}
	if (!class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
	{
		StallSeconds = 0;
		return;
	}
	StallSeconds++;
	Finished = FinishTimedOutActions("the takeover waited on it" @ StallSeconds @ "s", Names);
	if (Finished > 0)
	{
		`log("takeover: finished" @ Finished @ "timed-out visualization action(s) so the turn can start:" $ Names,, 'CoopHandoff');
	}
}

// Finishes every running visualization action past its time-out ("detected a time out, which will likely result in a
// hang"), as the game's DebugClearHangs does, and first takes the action's cameras off the camera stack through the
// release the game runs for a new unit selection (X2Action.HandleNewUnitSelection). ForceComplete stops the action's
// state code before the line that removes its camera, and the visualizer then destroys the finished tree, so nothing
// takes that camera off later. The stack updates only its active camera, the one of the highest priority: run
// 20261207-045240-test_evac_rejoin-o4jvqtks finished an X2Action_HiddenMovement at the host's takeover, whose camera
// (an X2Camera_LookAtActor, priority eCameraPriority_GameActions) has no end of its own, and the host's next
// X2Action_CameraLookAt (frame 632, its camera of priority eCameraPriority_LookAt in the stack) never arrived and held
// the visualizer for good. Running actions only: DebugClearHangs completes a finished action again, and in that run a
// finished X2Action_MarkerInterruptEnd popped the interruption stack a second time. Names: the classes finished. Each
// goes into TimedOutLogged first, so OnActionCompleted does not log its end again.
static function int FinishTimedOutActions(string Why, out string Names)
{
	local X2Action Action;
	local array<X2Action> Hung;
	local CoopTacticalRuleset Rules;
	local int Finished;

	Names = "";
	Rules = CoopTacticalRuleset(`TACTICALRULES);
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'X2Action', Action)
	{
		if (Action.IsInState('Executing') && Action.IsTimedOut())
		{
			Hung.AddItem(Action);
		}
	}
	// one action's end can end another's (an interrupt's end marker resumes the actions it interrupted)
	foreach Hung(Action)
	{
		if (Action.bCompleted)
		{
			continue;
		}
		`log("finished a timed-out visualization action, its cameras taken off the stack:" @ Action.Name @ "on frame"
			@ Action.CurrentHistoryIndex @ "after" @ int(Action.ExecutingTime) @ "s (" $ Why $ ")",, 'CoopTactical');
		Rules.TimedOutLogged.AddItem(Action);
		Action.HandleNewUnitSelection();
		Action.ForceComplete();
		Names @= Action.Class.Name;
		Finished++;
	}
	return Finished;
}

simulated function name GetNextTurnPhase(name CurrentState, optional name DefaultPhaseName='TurnPhase_End')
{
	if (CurrentState == 'TurnPhase_CoopHandoff' || CurrentState == 'TurnPhase_CoopLeaseOut' || CurrentState == 'TurnPhase_CoopLeaseReturn')
	{
		return 'TurnPhase_UnitActions';
	}
	return super.GetNextTurnPhase(CurrentState, DefaultPhaseName);
}

// A map actor names its state by ObjectID. Two things leave an actor naming no state of its class:
// - A loaded map gets one copy of a hackable's blueprint (the ADVENT tower) for each replacement marker on the
//   hackable's tile (XComAISpawnManager.CleanupReplacementActorsOnLevelLoad); the mission's creation spawned one
//   (SelectAndSpawnHackables). The load binds one copy to the hackable's state before it creates map actor states, and
//   XComDestructibleActor.FindExistingState passes over a state another actor visualizes, so each other copy makes a
//   state of its own there, in the start state. A single-player load does the same (run
//   20261130-011451-test_towercopies_solo). On a guest those are states the host does not have: the host ended a
//   mission with a rejoined guest's tower states 2943 and 2944 in its history (run 20261130-011451-test_towercopies),
//   and a guest crashed in the visibility manager as copy 288 submitted a new state from its tick at the guest's
//   take-over (run 20261130-001715-test_evac_rejoin). Each copy binds to the state of the bound actor of the same
//   archetype on its tile; no actor is destroyed, since world data may hold any of them.
// - A history re-read (OnHistoryRead) drops the states this machine created in the start state as it loaded the map
//   when the sender's history lacks them, and their IDs can name objects the sender created later: in that run, tower
//   288's state 2925 became the host's evac zone. Such an actor binds to the state of its class that matches it as
//   XComDestructibleActor.FindExistingState matches an actor to a loaded state (its ActorId, or its name and location)
//   and that no other actor names. Without one, its next GetState makes a state, as for any actor without one.
function BindMapActors(string Why)
{
	local XComDestructibleActor Actor;
	local XComInteractiveLevelActor Interactive;
	local array<XComDestructibleActor> Stale;
	local array<XComInteractiveLevelActor> Bound, Unbound;
	local array<int> Named;
	local XComGameState_Destructible ObjectState, Match;
	local XComGameState_BaseObject NamedObject;
	local ActorIdentifier Id;
	local XComWorldData World;
	local TTile Tile;
	local int i, Copies, Rebound;

	foreach AllActors(class'XComDestructibleActor', Actor)
	{
		if (StateOfActor(Actor) != none)
		{
			Named.AddItem(Actor.ObjectID);
		}
		else if (Actor.ObjectID > 0)
		{
			Stale.AddItem(Actor);
		}
	}
	foreach Stale(Actor)
	{
		Id = Actor.GetActorId();
		Match = none;
		foreach CachedHistory.IterateByClassType(class'XComGameState_Destructible', ObjectState)
		{
			if (Named.Find(ObjectState.ObjectID) != INDEX_NONE
				|| (XComInteractiveLevelActor(Actor) != none && XComGameState_InteractiveObject(ObjectState) == none))
			{
				continue;
			}
			if (ObjectState.ActorId == Id)
			{
				Match = ObjectState;
				break;
			}
			if (Match == none && ObjectState.ActorId.ActorName == Id.ActorName && VSizeSq(ObjectState.ActorId.Location - Id.Location) < 0.0001f)
			{
				Match = ObjectState;
			}
		}
		NamedObject = CachedHistory.GetGameStateForObjectID(Actor.ObjectID);
		`log("map actor" @ PathName(Actor) @ "named object" @ Actor.ObjectID @ "(" $ ((NamedObject != none) ? string(NamedObject.Class.Name) : "none")
			$ "):" @ ((Match != none) ? "bound to state" @ Match.ObjectID : "no state of its class matches it"),, 'CoopTactical');
		if (Match != none)
		{
			Actor.SetObjectIDFromState(Match);
			Named.AddItem(Match.ObjectID);
			Rebound++;
		}
	}
	foreach AllActors(class'XComInteractiveLevelActor', Interactive)
	{
		if (StateOfActor(Interactive) != none)
		{
			Bound.AddItem(Interactive);
		}
		else
		{
			Unbound.AddItem(Interactive);
		}
	}
	World = `XWORLD;
	foreach Unbound(Interactive)
	{
		Tile = World.GetTileCoordinatesFromPosition(Interactive.Location);
		for (i = 0; i < Bound.Length; i++)
		{
			if (Bound[i].ObjectArchetype == Interactive.ObjectArchetype && World.GetTileCoordinatesFromPosition(Bound[i].Location) == Tile)
			{
				Interactive.SetObjectIDFromState(StateOfActor(Bound[i]));
				Copies++;
				`log("replacement copy" @ PathName(Interactive) @ "bound to state" @ Bound[i].ObjectID @ "of" @ PathName(Bound[i]),, 'CoopTactical');
				break;
			}
		}
	}
	`log("map actors after" @ Why $ ": rebound" @ Rebound @ "of" @ Stale.Length @ "naming no state of their class; replacement copies: bound"
		@ Copies @ "of" @ Unbound.Length @ "unbound interactive actors; bound before:" @ Bound.Length,, 'CoopTactical');
}

// The state an actor names, when it is of the actor's class (an interactive actor's is an interactive object)
function XComGameState_Destructible StateOfActor(XComDestructibleActor Actor)
{
	local XComGameState_Destructible ObjectState;

	ObjectState = XComGameState_Destructible(CachedHistory.GetGameStateForObjectID(Actor.ObjectID));
	return (XComInteractiveLevelActor(Actor) == none || XComGameState_InteractiveObject(ObjectState) != none) ? ObjectState : none;
}

// The engine re-reads the history it receives (a partial history, or a whole one during the mission) with the
// history's new-state delegates set aside (XCom2.exe+0xdf7c20), so the visibility manager builds no frame from it and
// its frames keep naming the objects of the history this machine had. The game reads each object a frame names without
// a null check: a guest crashed at its take-over on an object its own load had created, which the re-read dropped
// (runs 20261130-181553-test_relay and 20261130-001715-test_evac_rejoin). After each re-read, a civilian's yell frames
// get a visualization this machine can run (CoopNoiseAlert), map actors bind to the new history's states, and the
// visibility frames are built again as a load builds them (LoadTacticalGame), before the replay steps through the
// received frames.
function OnHistoryRead(string Why)
{
	class'CoopNoiseAlert'.static.RepairHistory(Why);
	class'CoopSharedTurn'.static.FramesArrived(self, Why);
	BindMapActors(Why);
	bVisibilityStale = true;
	StaleSinceMs = class'CoopFormat'.static.NowMs();
	RebuildVisibilityWhenIdle();
}

// The rebuild sets every visualizer's visibility, which the game does only while no visualization runs
// (X2VisibilityObserver.OnVisualizationIdle); it waits for that, and for the end of a map load, whose own sequence
// builds the frames.
function RebuildVisibilityWhenIdle()
{
	if (!bVisibilityStale)
	{
		return;
	}
	if (IsInState('LoadTacticalGame') || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
	{
		SetTimer(0.1f, false, nameof(RebuildVisibilityWhenIdle));
		return;
	}
	RebuildVisibility();
}

// InitialUpdate builds one frame from the history's current state. While this machine watches, that is the frame the
// replay shows, so the replay steps through the received frames from it and shows no visibility ahead of them. The
// replay sets the history's current index at each step (XComReplayMgr.StepReplayForward); the re-read of a partial
// history leaves it at the last frame (run 20261130-195925-test_relay: "frames=976 shown=971 current=975"), and that of
// a whole history at the sender's index (run 20261130-202202-test_relay_rejoin: "frames=474 shown=466 current=466").
// On the frames it has, InitialUpdate builds on the newest one and keeps its objects: Clear drops them first.
function RebuildVisibility()
{
	local int Started, Frames;

	Started = class'CoopFormat'.static.NowMs();
	Frames = CachedHistory.GetNumGameStates();
	if (ShownFrame() >= 0)
	{
		CachedHistory.SetCurrentHistoryIndex(ShownFrame());
	}
	VisibilityMgr.Clear();
	VisibilityMgr.InitialUpdate();
	VisibilityMgr.ActorVisibilityMgr.OnVisualizationIdle();
	bVisibilityStale = false;
	`log("visibility rebuilt at frame" @ CachedHistory.GetCurrentHistoryIndex() @ "of" @ (Frames - 1) @ "in"
		@ (class'CoopFormat'.static.NowMs() - Started) @ "ms," @ (Started - StaleSinceMs) @ "ms after the history read; frames added:"
		@ (CachedHistory.GetNumGameStates() - Frames),, 'CoopHandoff');
}

simulated state LoadTacticalGame
{
	simulated function CreateMapActorGameStates()
	{
		BindMapActors("loading the map");
		super.CreateMapActorGameStates();
	}

	// The begin block waits on this before and after its visualizer sync, and then stops the loading movie (on a
	// guest that enters as a watcher, CoopAction_HideLoadingScreen left the movie to it). A guest's loading screen
	// (CoopMissionLoading) loads once the map's UI is built, in the start state's visuals, and the load also waits for
	// it to be up before it stops the movie, at most CoopMissionLoading.HOLD_SECONDS: with the screen loaded in the
	// stop's frame, the movie ended before it drew in run 20261207-131700-test_mission-hduwi0zl, and the map showed
	// black for 0.05 s.
	simulated function bool WaitingForVisualizer()
	{
		return global.WaitingForVisualizer() || class'CoopMissionLoading'.static.HoldLoadingMovie();
	}

	// A guest that enters a running mission loads it "in replay" (PostBeginPlay), and in replay the base skips the sync
	// to the newest frame that a save load runs here (X2TacticalGameRuleset.LoadTacticalGame.SyncVisualizationMgr), so
	// every visualizer would keep the start state. Sync them here, as the game's replay does when it jumps to a frame,
	// while the load is still processing: a pawn takes its death pose on a sync only then
	// (XComUnitPawn.GameStateResetVisualizer reads bProcessingLoad), and the begin block waits for the sync's actions
	// before it clears that flag. A sync after the load (in PerformingReplay) leaves every unit killed before the join
	// upright on the guest, with no flag and no animation (a join to a loaded Gatecrasher save). An evac zone placed
	// before the join gets its visualizer and flare here too (the Chosen ambush's
	// mission-start zone, run 20261129-210201-test_ambush_guestclock; a rejoin, 20261129-220338-test_evac_rejoin).
	// The replay starts at this frame (PerformingReplay): a death in a frame that comes later plays as it played.
	// The loading movie plays on through this sync (CoopAction_HideLoadingScreen), so the begin block then keeps the
	// map black for 4 s under the loading screen, and the dead lie down 2 s after the sync, before the map shows.
	// Every load first registers again the listeners the base load leaves to the save's event manager
	// (CoopListenerRepair): from here on the players have their visualizers, which XComGameState_Player's registration
	// calls into, and the load's Kismet event and first visibility update, which reach those listeners, come later.
	function SyncVisualizationMgr()
	{
		local int Frame;

		super.SyncVisualizationMgr();
		class'CoopListenerRepair'.static.RepairListeners("loading the mission");
		if (!class'CoopTactical'.default.bEnterMissionWatching)
		{
			return;
		}
		Frame = CachedHistory.GetNumGameStates() - 1;
		CoopReplay().JumpReplayToFrame(Frame);
		`log("joining: visualizers synced during the load to frame" @ Frame $ "; units down (death pose):"
			@ UnitList("down") $ "; removed from play:" @ UnitList("removed"),, 'CoopHandoff');
	}

	// The IDs of the units in one group, or "none": "removed" (removed from play), "down" (dead, bleeding out or
	// unconscious, still in play) or "standing" (down, not carried, and its pawn has not begun to lie down: a load lays
	// it down 2 s after the sync, XComUnitPawn.DelayPlayDyingOnLoad).
	function string UnitList(string Group)
	{
		local XComGameState_Unit Unit;
		local XGUnit Visualizer;
		local XComUnitPawn Pawn;
		local string IDs;
		local bool bIn;

		foreach CachedHistory.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (Unit.GetMyTemplate() == none || Unit.GetMyTemplate().bIsCosmetic)
			{
				continue;
			}
			bIn = (Group == "removed") ? Unit.bRemovedFromPlay : (!Unit.bRemovedFromPlay && (!Unit.IsAlive() || Unit.IsIncapacitated()));
			if (bIn && Group == "standing")
			{
				Visualizer = XGUnit(Unit.GetVisualizer());
				Pawn = (Visualizer != none) ? Visualizer.GetPawn() : none;
				bIn = Pawn != none && !Pawn.bPlayedDeath && !Pawn.bProcessingDeathOnLoad
					&& Unit.GetUnitAffectedByEffectState(class'X2AbilityTemplateManager'.default.BeingCarriedEffectName) == none;
			}
			if (bIn)
			{
				IDs $= ((IDs != "") ? "," : "") $ Unit.ObjectID;
			}
		}
		return (IDs != "") ? IDs : "none";
	}

	// The load's last step clears the camera's black fade (the map shows) and moves on: a guest's loading screen
	// (CoopMissionLoading) covered the map until then, and a joining guest's dead lay down under it. The screen ends
	// here unless it waits for a host that left during the load (CoopMissionLoading.MissionMapShown).
	simulated event EndState(name NextStateName)
	{
		super.EndState(NextStateName);
		if (class'CoopTactical'.default.bEnterMissionWatching)
		{
			`log("joining: the mission map shows; units down still standing:" @ UnitList("standing"),, 'CoopHandoff');
		}
		class'CoopMissionLoading'.static.MissionMapShown();
	}
}

simulated state TurnPhase_UnitActions
{
	simulated event BeginState(name PreviousStateName)
	{
		local XComGameState_BattleData BattleData;
		local int ResumeAt;

		if (!bResumeAfterHandoff)
		{
			// a campaign started with the new campaign screen's co-op box ticked becomes a co-op one in its first
			// mission, which was built as a single-player one (CoopNewCampaign, CoopLink.HostFirstMission)
			if (!bMissionSent && class'CoopTactical'.default.bHandoff && !class'CoopRole'.static.CoopActive()
				&& !class'CoopRole'.static.IsGuest() && class'CoopNewCampaign'.static.TakeHostRequest(true))
			{
				class'CoopLink'.static.HostFirstMission();
				StartCoopTimers("the first mission became a co-op one");
			}
			// host: the first unit actions of the mission bring the guests in. The mission was built
			// without a connection (CoopLink.HostCloseForMission); reopen it before the base advances
			// initiative, so a guest's group is handed over once its player is back. A save made inside the mission
			// was loaded, or Restart Mission rebuilt it, when bLoadingSavedGame is set (guests watch, they never get
			// here first).
			if (!bMissionSent && class'CoopTactical'.default.bHandoff && class'CoopRole'.static.CoopActive() && class'CoopRole'.static.IsHost())
			{
				bMissionSent = true;
				class'CoopLink'.static.HostMissionStart(bLoadingSavedGame);
			}
			if (PreviousStateName != 'TurnPhase_CoopStartHold' && StartHolds())
			{
				GotoState('TurnPhase_CoopStartHold');
				return;
			}
			super.BeginState(PreviousStateName);
			return;
		}
		bResumeAfterHandoff = false;
		// A guest that joined the mission came in through LoadTacticalGame, which sets the base's
		// bLoadingSavedGame (privatewrite); while it is set, BeginInitiativeTurn, EndInitiativeTurn and
		// NextInitiativeGroup submit no turn frames. The base load path clears it: run it once.
		// (Test 2026-11-12: without this the guest's turn end never reached BattleData and the host resumed
		// at the guest's group instead of the aliens.)
		if (bLoadingSavedGame)
		{
			super.BeginState(PreviousStateName);
			`log("first turn after joining: base load path ran, bLoadingSavedGame=" $ bLoadingSavedGame,, 'CoopHandoff');
		}
		// begin the initiative the other machine handed over (it skipped BeginInitiativeTurn for it)
		UnitActionInitiativeIndex = ResumeIndex;
		RefreshInitiativeReferences();
		if (CachedUnitActionInitiativeRef.ObjectID != ResumeInitiativeID)
		{
			BattleData = XComGameState_BattleData(CachedHistory.GetGameStateForObjectID(CachedBattleDataRef.ObjectID));
			ResumeAt = BattleData.PlayerTurnOrder.Find('ObjectID', ResumeInitiativeID);
			`log("WARNING resume: index" @ ResumeIndex @ "gives initiative" @ CachedUnitActionInitiativeRef.ObjectID @ "but the switch named" @ ResumeInitiativeID
				$ (ResumeAt == INDEX_NONE ? ", which is not in the turn order" : ", at index" @ ResumeAt),, 'CoopHandoff');
			if (ResumeAt != INDEX_NONE)
			{
				UnitActionInitiativeIndex = ResumeAt;
				RefreshInitiativeReferences();
			}
		}
		class'CoopListenerRepair'.static.RepairAll(bLeaseResume ? "taking the token" : "taking over");
		if (class'CoopTactical'.static.SharedTurns())
		{
			QueuePendingScampers();
		}
		if (bLeaseResume)
		{
			// shared turns: the initiative began on the host; the turn goes on from the last action
			bLeaseResume = false;
			bSkipRemainingTurnActivty = false;
			if (class'CoopRole'.static.IsGuest())
			{
				class'CoopSharedTurn'.static.OnLeaseBegun();
			}
			`log("resumed the shared turn at initiative" @ CachedUnitActionInitiativeRef.ObjectID @ "index" @ UnitActionInitiativeIndex
				$ "; input" @ XComTacticalController(GetALocalPlayerController()).GetInputState(),, 'CoopHandoff');
			return;
		}
		BeginInitiativeTurn((ResumeFlags & 1) != 0, (ResumeFlags & 2) != 0);
		bSkipRemainingTurnActivty = false;
		`log("resumed unit actions at initiative" @ CachedUnitActionInitiativeRef.ObjectID @ "index" @ UnitActionInitiativeIndex,, 'CoopHandoff');
	}

	// An initiative another machine runs is begun there, not here (see HandoverIndex).
	simulated function bool BeginInitiativeTurn(bool bBeginInterruptedInitiative, bool bResumeFromInterruptedInitiative)
	{
		local bool bBegun;

		if (!bLoadingSavedGame && CachedUnitActionInitiativeRef.ObjectID >= 0 && HandoffActive()
			&& class'CoopTactical'.static.IsInitiativeRemote(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID)))
		{
			HandoverIndex = UnitActionInitiativeIndex;
			HandoverFlags = (bBeginInterruptedInitiative ? 1 : 0) + (bResumeFromInterruptedInitiative ? 2 : 0);
			return true;    // NextInitiativeGroup below hands over
		}
		// the host begins a guest's group itself (that guest does not play): the turn stays the host's to the end
		if (!bLoadingSavedGame && HandoffActive() && class'CoopRole'.static.IsHost() && CachedUnitActionInitiativeRef.ObjectID > 0
			&& !class'CoopTactical'.static.SharedTurns())
		{
			class'CoopDropWait'.default.HostTurnSlot = class'CoopTactical'.static.GuestOfInitiative(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID));
			if (class'CoopDropWait'.default.HostTurnSlot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			{
				class'CoopDropWait'.default.HostTurnSlot = -1;
			}
		}
		bBegun = super.BeginInitiativeTurn(bBeginInterruptedInitiative, bResumeFromInterruptedInitiative);
		// shared turns: the host's token follows the initiative (a loaded mid-mission save begins one too)
		if (class'CoopTactical'.static.SharedTurns() && class'CoopRole'.static.IsHost() && CachedUnitActionInitiativeRef.ObjectID > 0)
		{
			class'CoopSharedTurn'.static.OnInitiativeBegun(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID));
		}
		// whose turn it is, for every player. A loaded game replays its first begin: the host shows that turn as it
		// resumes (a guest that joins it is told with the banner of the turn in progress)
		if (CachedUnitActionInitiativeRef.ObjectID > 0 && (!bLoadingSavedGame || class'CoopRole'.static.IsHost()))
		{
			class'CoopTurnBanner'.static.OnLocalInitiativeBegun(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID), bLoadingSavedGame);
		}
		return bBegun;
	}

	// Shared turns: the game's pick of the next soldier that can act goes to one of this machine's player's own
	// (CoopTacticalController.KeepOwnSelection), and the player gets the active-unit input for the soldier that stays
	// selected from watching (CoopTacticalController.GiveInputBack).
	simulated function bool ActionsAvailable()
	{
		local CoopTacticalController TC;
		local int Before;
		local bool bAvailable;

		TC = CoopTacticalController(GetALocalPlayerController());
		Before = (TC != none) ? TC.ControllingUnit.ObjectID : 0;
		bAvailable = super.ActionsAvailable();
		if (bAvailable && TC != none && class'CoopTactical'.static.SharedTurns())
		{
			TC.KeepOwnSelection(Before);
			TC.GiveInputBack(CachedUnitActionPlayerRef.ObjectID == TC.ControllingPlayer.ObjectID);
		}
		return bAvailable;
	}

	// After the base advances initiative: if the new entry runs on another machine, hand over. The host waits first for
	// a guest who is away (CoopDropWait). With shared turns a guest runs the initiative only for one action: when its
	// loop ends (no soldier can act), the token goes back and the host advances the initiative.
	simulated function bool NextInitiativeGroup()
	{
		local bool bMore;

		if (class'CoopTactical'.static.SharedTurns() && class'CoopRole'.static.IsGuest() && !HasTacticalGameEnded())
		{
			ReturnLease("the turn's loop ended here");
			return true;
		}
		bMore = super.NextInitiativeGroup();
		if (bMore && HandoffActive() && class'CoopTactical'.static.IsInitiativeRemote(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID)))
		{
			if (class'CoopRole'.static.IsHost() && class'CoopDropWait'.static.IsAwaited(class'CoopTactical'.static.ControllerOfInitiative(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID))))
			{
				GotoState('TurnPhase_CoopAwait');
				return bMore;
			}
			`log("initiative" @ CachedUnitActionInitiativeRef.ObjectID @ "runs on another machine: handing over",, 'CoopHandoff');
			GotoState('TurnPhase_CoopHandoff');
		}
		return bMore;
	}
}

// Host: the next group's player is away (CoopDropWait): its turn waits, with no time limit. The other groups and the
// aliens played on until this turn came. Nothing is recorded in the history: the wait is this machine's. Its end hands
// the turn over (the player is back), or the host begins it itself (it pressed Take over now or Start without them).
simulated state TurnPhase_CoopAwait
{
	simulated event BeginState(name PreviousStateName)
	{
		AwaitSlot = class'CoopTactical'.static.ControllerOfInitiative(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID));
		`log("the turn of player" @ AwaitSlot @ "(initiative" @ CachedUnitActionInitiativeRef.ObjectID
			$ ") waits for it with no time limit, until it watches the mission or the host presses Take over now or Start without them",, 'CoopHandoff');
	}

Begin:
	while (WaitingForVisualizer())
	{
		sleep(0.0);
	}
	XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
	while (class'CoopDropWait'.static.IsAwaited(AwaitSlot))
	{
		sleep(0.25);
	}
	if (class'CoopTactical'.static.IsInitiativeRemote(CachedHistory.GetGameStateForObjectID(CachedUnitActionInitiativeRef.ObjectID)))
	{
		`log("player" @ AwaitSlot @ "is back: its turn is handed over (initiative" @ CachedUnitActionInitiativeRef.ObjectID $ ")",, 'CoopHandoff');
		GotoState('TurnPhase_CoopHandoff');
	}
	else
	{
		`log("the host plays the turn of player" @ AwaitSlot @ "(initiative" @ CachedUnitActionInitiativeRef.ObjectID $ ")",, 'CoopHandoff');
		ResumeInitiativeID = CachedUnitActionInitiativeRef.ObjectID;
		ResumeIndex = HandoverIndex;
		ResumeFlags = HandoverFlags;
		bResumeAfterHandoff = true;
		GotoState('TurnPhase_UnitActions');
	}
}

// Host, in either turn mode (the user's decisions Q116, Q167): what this round's unit actions wait for before the XCom
// turn begins (TurnPhase_CoopStartHold). The first turn of a map the host built (bFirstRound: a launch, a transfer to the
// mission's next map) waits until every guest on its way to the map watches it, so the turn and its banner begin on
// every machine together. A later XCom turn whose begin splits a squad nobody owns (CoopSquadSplit, a campaign that
// became a co-op one inside a mission) waits for the guests on their way too, so a guest that joined the running mission
// and still loads it gets its soldiers at that turn and not one turn later; the split runs where the split's own rules
// let it (shared turns, or per-player turns with CoopTactical.bSplitXComGroupAtStart). A loaded game (a save, Restart
// Mission) resumes its turn without a hold: the base begins it in the load path (bLoadingSavedGame), and a turn saved
// after its begin must not begin again. Who is on the way: CoopDropWait.OnItsWay.
static function int StartHoldKind(bool bFirstRound, bool bLoadedGame, bool bShared, array<int> SoldierOwners)
{
	if (bLoadedGame)
	{
		return HOLD_NONE;
	}
	if (bFirstRound)
	{
		return HOLD_FIRST_TURN;
	}
	if ((bShared || class'CoopTactical'.default.bSplitXComGroupAtStart) && class'CoopSquadSplit'.static.ShouldSplit(SoldierOwners, 1))
	{
		return HOLD_SQUAD_SPLIT;
	}
	return HOLD_NONE;
}

// Host, at each round's unit actions: whether the XCom turn waits for the guests on their way (StartHoldKind). A guest
// whose connection closes while it loads is away: its soldiers hold and the turn goes on (Q124).
function bool StartHolds()
{
	local array<XComGameState_Unit> Soldiers;
	local array<int> Owners;
	local bool bFirstRound;

	bFirstRound = !bStartLooked;
	bStartLooked = true;
	if (!class'CoopTactical'.default.bHandoff || !class'CoopRole'.static.CoopActive() || !class'CoopRole'.static.IsHost())
	{
		return false;
	}
	if (!bFirstRound)
	{
		class'CoopSquadSplit'.static.Squad(Soldiers, Owners);
	}
	StartHold = StartHoldKind(bFirstRound, bLoadingSavedGame, class'CoopTactical'.static.SharedTurns(), Owners);
	if (StartHold == HOLD_NONE)
	{
		if (bFirstRound)
		{
			`log("start hold: none: a loaded game resumes its turn",, 'CoopShared');
		}
		return false;
	}
	StartHoldAt = class'CoopLink'.static.Now();
	StartHoldWhy.Length = 0;
	if (StartHoldLook() == 0)
	{
		if (StartHold == HOLD_FIRST_TURN)
		{
			`log("start hold: none: no guest is on its way to this map",, 'CoopShared');
		}
		return false;
	}
	if (StartHold == HOLD_SQUAD_SPLIT)
	{
		`log("start hold: the squad splits at this XCom turn's begin:" @ Soldiers.Length @ "soldiers nobody owns",, 'CoopShared');
	}
	return true;
}

// The guests that hold the turn now; logs each guest that begins to hold it, holds it for another reason, or no longer
// holds it, and why.
function int StartHoldLook()
{
	local string Why;
	local int Slot, Holding;

	StartHoldWhy.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	for (Slot = 1; Slot < StartHoldWhy.Length; Slot++)
	{
		Why = class'CoopDropWait'.static.OnItsWay(Slot);
		if (Why != StartHoldWhy[Slot])
		{
			if (Why == "" && StartHold == HOLD_SQUAD_SPLIT)
			{
				`log("start hold: player" @ Slot @ "no longer holds the squad split's turn after" @ class'CoopLink'.static.Now() - StartHoldAt
					@ "s:" @ class'CoopDropWait'.static.NotOnItsWay(Slot),, 'CoopShared');
			}
			else if (Why == "")
			{
				`log("start hold: player" @ Slot @ "no longer holds the first turn after" @ class'CoopLink'.static.Now() - StartHoldAt
					@ "s:" @ class'CoopDropWait'.static.NotOnItsWay(Slot),, 'CoopShared');
			}
			else if (StartHold == HOLD_SQUAD_SPLIT)
			{
				`log("start hold: the squad split's turn waits for player" @ Slot $ ":" @ Why,, 'CoopShared');
			}
			else
			{
				`log("start hold: the first turn waits for player" @ Slot $ ":" @ Why,, 'CoopShared');
			}
			StartHoldWhy[Slot] = Why;
		}
		if (Why != "")
		{
			Holding++;
		}
	}
	return Holding;
}

// Host: the XCom turn waits for the guests on their way to this map (StartHolds). The game's own wait: the
// rules stand before the turn's begin and the player's input is off, as in another player's turn; the wait box says
// whom the turn waits for (CoopStatusLine) and holds Start without them. Nothing is recorded in the history. Its end
// begins the turn here, which shows its banner and sends it to every guest (CoopTurnBanner.OnLocalInitiativeBegun).
// It looks every frame, also while the mission's start still plays on the visualizer, which the turn waits for in any
// case (TurnPhase_UnitActions): a guest seen away then does not hold the turn past it (8.4 s of a visualizer wait with
// no look in run 20261208-032453-test_shared_start_guest_drops-zb40bo0f). A mission end ends the hold, as it ends the
// turn in TurnPhase_UnitActions: an EndBattle while a guest loaded waited 7.3 s for the guest to watch (run
// 20261210-032210-test_mission_load_cut[return]-3rhctegu).
simulated state TurnPhase_CoopStartHold
{
Begin:
	while (WaitingForVisualizer() && !HasTacticalGameEnded() && StartHoldLook() > 0)
	{
		sleep(0.0);
	}
	if (!HasTacticalGameEnded() && StartHoldLook() > 0)
	{
		XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
		if (StartHold == HOLD_SQUAD_SPLIT)
		{
			`log("start hold: input" @ XComTacticalController(GetALocalPlayerController()).GetInputState() @ "until the squad split's turn begins",, 'CoopShared');
		}
		else
		{
			`log("start hold: input" @ XComTacticalController(GetALocalPlayerController()).GetInputState() @ "until the first turn begins",, 'CoopShared');
		}
		// every frame: the turn begins in the frame the last guest is seen watching or away
		while (!HasTacticalGameEnded() && StartHoldLook() > 0)
		{
			sleep(0.0);
		}
	}
	if (HasTacticalGameEnded())
	{
		`log("start hold: ends after" @ class'CoopLink'.static.Now() - StartHoldAt @ "s: the mission ended",, 'CoopShared');
		GotoState('EndTacticalGame');
	}
	else
	{
		`log("start hold: ends after" @ class'CoopLink'.static.Now() - StartHoldAt @ "s: every guest on its way watches the mission or is away;"
			@ "the turn begins once the visualizer is idle",, 'CoopShared');
		GotoState('TurnPhase_UnitActions');
	}
}

// Host: the mission is over; close the connection so the summary, after action and return run as
// single player (CoopLink.HostCloseForReturn).
// Guest: the mission ended on its own turn (its soldiers or the map's scripts ended it). The host owns the
// campaign and runs the end: CoopGuestEndedMission hands it the frames.
simulated state EndTacticalGame
{
	simulated event BeginState(name PreviousStateName)
	{
		if (class'CoopRole'.static.IsGuest() && HandoffActive())
		{
			GotoState('CoopGuestEndedMission');
			return;
		}
		class'CoopLink'.static.HostCloseForReturn();
		super.BeginState(PreviousStateName);
	}
}

// Guest: send the host the end's loss type, then the frames with the end among them, and wait. The host's
// return to the Avenger takes this machine off the map, as when the mission ends on the host's turn.
simulated state CoopGuestEndedMission
{
Begin:
	XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
	while (!class'CoopTacticalNet'.static.SendTurnFrames("CoopMissionEnd",
		class'CoopTacticalNet'.static.MissionEndParams(LoseType, bPromptForRestart)))
	{
		sleep(0.5);
	}
	`log("mission ended on this machine's turn: frames sent to the host (" $ `XCOMNETMANAGER.OutGameData.Length
		@ "pieces queued, loss type" @ LoseType $ ", restart prompt" @ bPromptForRestart $ ")",, 'CoopHandoff');
	class'CoopHistoryPacer'.static.TakeOver();
}

// Host: "CoopMissionEnd" from the guest whose turn it is; the frames follow it.
function OnRemoteMissionEnd(UICombatLoseType InLoseType, bool bInPromptForRestart)
{
	LoseType = InLoseType;
	bPromptForRestart = bInPromptForRestart;
	bRemoteEndPending = true;
}

// Guest: the map's scripts moved the mission on to its next map (Transfer To New Mission) on this machine's turn.
// The host builds that map: send it the transfer, then the frames with the kismet's frame among them, and stop the
// turn (CoopGuestTransferred). The host's close for the build takes this machine off the map, as for a transfer on
// the host's turn.
function GuestTransfer(string MissionType, array<StateObjectReference> Captured, array<StateObjectReference> Evac)
{
	TransferType = MissionType;
	TransferParams.Length = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), TransferParams);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(MissionType, TransferParams);
	AddRefsParam(Captured, TransferParams);
	AddRefsParam(Evac, TransferParams);
	XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
	GotoState('CoopGuestTransferred');
}

// Guest: its turn moved the mission on (GuestTransfer). The turn stops here, as the travel stops it in a single
// player game: with no action left (the turn's last action completed the lead-up) TurnPhase_UnitActions would
// end the turn and hand it over while the host builds the next map.
simulated state CoopGuestTransferred
{
Begin:
	while (!class'CoopTacticalNet'.static.SendTurnFrames("CoopTransfer", TransferParams))
	{
		sleep(0.5);
	}
	`log("transfer to" @ TransferType @ "on this machine's turn: sent to the host with the turn's frames ("
		$ `XCOMNETMANAGER.OutGameData.Length @ "pieces queued)",, 'CoopHandoff');
	class'CoopHistoryPacer'.static.TakeOver();
}

// Host: "CoopTransfer" from the guest whose turn it is; its frames follow.
function OnRemoteTransfer(array<byte> Params)
{
	RemoteTransferType = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
	RemoteTransferCaptured = GetRefsParam(Params);
	RemoteTransferEvac = GetRefsParam(Params);
	`log("transfer to" @ RemoteTransferType @ "announced on player" @ WatchingSlot $ "'s turn; waiting for its frames",, 'CoopHandoff');
}

static function AddRefsParam(array<StateObjectReference> Refs, out array<byte> Params)
{
	local StateObjectReference Ref;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Refs.Length, Params);
	foreach Refs(Ref)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Ref.ObjectID, Params);
	}
}

static function array<StateObjectReference> GetRefsParam(out array<byte> Params)
{
	local array<StateObjectReference> Refs;
	local StateObjectReference Ref;
	local int Count;

	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	while (Refs.Length < Count)
	{
		Ref.ObjectID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Refs.AddItem(Ref);
	}
	return Refs;
}

// Host: the frames of a guest's turn are in. When that turn moved the mission on, or ended it, stop watching
// (once the visualizer has shown the frames) and run the transfer or the end here (EndReplay).
function OnPartialHistory()
{
	local XComGameStateContext_TacticalGameRule Context;
	local int i, StartIndex;

	if (RemoteTransferType != "" && !bRemoteTransfer)
	{
		`log("transfer to" @ RemoteTransferType @ "from player" @ WatchingSlot $ "'s turn: its frames are in, the host builds the next map",, 'CoopHandoff');
		WatchingSlot = -1;
		bRemoteTransfer = true;
		CoopReplay().RequestPauseReplay();    // -> EndReplay -> the transfer
		WatchTakeover();
		return;
	}
	if (!bRemoteEndPending)
	{
		return;
	}
	bRemoteEndPending = false;
	StartIndex = CachedHistory.FindStartStateIndex();
	for (i = CachedHistory.GetNumGameStates() - 1; i > StartIndex; --i)
	{
		Context = XComGameStateContext_TacticalGameRule(CachedHistory.GetGameStateFromHistory(i).GetContext());
		if (Context != none && Context.GameRuleType == eGameRule_TacticalGameEnd)
		{
			break;
		}
	}
	if (i <= StartIndex)
	{
		`log("WARNING mission end announced, but the frames hold no end",, 'CoopHandoff');
		return;
	}
	TacticalGameEndIndex = i;
	`log("mission ended on player" @ WatchingSlot $ "'s turn: running its end here (end frame" @ i
		$ ", loss type" @ LoseType $ ", restart prompt" @ bPromptForRestart $ ")",, 'CoopHandoff');
	WatchingSlot = -1;
	bRemoteEnded = true;
	CoopReplay().RequestPauseReplay();    // -> EndReplay -> EndTacticalGame
	WatchTakeover();
}

simulated state TurnPhase_CoopHandoff
{
	simulated event BeginState(name PreviousStateName)
	{
		BeginState_RulesAuthority(none);    // the receiver continues after this phase (GetNextTurnPhase)
	}

Begin:
	while (WaitingForVisualizer())
	{
		sleep(0.0);
	}
	XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
	AcksNeeded = class'CoopRole'.static.IsHost() ? Max(1, class'CoopRole'.default.ConnectedSlots.Length) : 1;
	while (!class'CoopTacticalNet'.static.SendTurnFrames(""))
	{
		sleep(0.5);
	}
	`log("handoff: partial history sent (" $ `XCOMNETMANAGER.OutGameData.Length @ "pieces queued, base"
		@ `XCOMNETMANAGER.BaseHistoryData.Length @ "bytes), waiting for ack",, 'CoopHandoff');
	class'CoopHistoryPacer'.static.TakeOver();
	while (AcksNeeded > 0)
	{
		sleep(0.0);
	}
	HandedInitiativeID = CachedUnitActionInitiativeRef.ObjectID;
	class'CoopTurnBanner'.static.OnHandedOver();
	WatchingSlot =class'CoopTactical'.static.ControllerOfInitiative(CachedHistory.GetGameStateForObjectID(HandedInitiativeID));
	if (WatchingSlot == class'CoopRole'.static.LocalSlot())
	{
		// the player we were handing to left meanwhile: its group is ours now
		`log("handoff: target left, keeping initiative" @ HandedInitiativeID,, 'CoopHandoff');
		WatchingSlot = -1;
		ResumeInitiativeID = HandedInitiativeID;
		ResumeIndex = HandoverIndex;
		ResumeFlags = HandoverFlags;
		bResumeAfterHandoff = true;
		GotoState('TurnPhase_UnitActions');
	}
	else
	{
		class'CoopTacticalKismet'.static.Send();    // ahead of the switch: the receiver begins its turn with it
		class'CoopTacticalNet'.static.SendSwitchTurn(WatchingSlot, HandedInitiativeID, HandoverIndex, HandoverFlags);
		`log("handoff: switch sent, watching player" @ WatchingSlot,, 'CoopHandoff');
		LogReplayJump("handoff");
		bHandingOver = true;            // ResumeReplay enters PerformingReplay before it starts playback itself
		CoopReplay().ResumeReplay();    // -> ResumeReplay() -> PerformingReplay, then playback
		bHandingOver = false;
	}
}

// Host, shared turns: the token goes to guest LeaseSlot. The guest holds every frame (CoopSharedTurn grants only
// after the sync), so the hand-over is the kismet state and "CoopTokenGrant"; the host then watches that guest. The
// guest continues the initiative without beginning it. The host's input goes to watching as a watcher's does
// (CoopTacticalController.LookOnly): a targeting the host's player has open closes. Left open, the look-only input
// came on under its raised HUD, and it closed only when the guest's frames came, or never in a lease returned unused.
simulated state TurnPhase_CoopLeaseOut
{
Begin:
	while (WaitingForVisualizer())
	{
		sleep(0.0);
	}
	if (CoopTacticalController(GetALocalPlayerController()).PickerOpen())
	{
		// the player's open targeting stays through the guest's plain moves (CoopSharedTurn.FramesArrived closes it for any
		// other frame); the replay's start leaves the input as it is (CoopReplayMgr.SetInputState)
		class'CoopSharedTurn'.default.bPickerHold = true;
		`log("shared turn: the open targeting of soldier" @ CoopTacticalController(GetALocalPlayerController()).ControllingUnit.ObjectID
			@ "stays through the grant to player" @ LeaseSlot,, 'CoopShared');
	}
	else
	{
		CoopTacticalController(GetALocalPlayerController()).LookOnly(false);
	}
	HandedInitiativeID = CachedUnitActionInitiativeRef.ObjectID;
	HandoverIndex = UnitActionInitiativeIndex;
	HandoverFlags = 0;
	if (class'CoopRole'.default.ConnectedSlots.Find(LeaseSlot) == INDEX_NONE)
	{
		class'CoopSharedTurn'.static.GrantFailed(LeaseSlot);
		class'CoopSharedTurn'.default.bPickerHold = false;
		ResumeInitiativeID = HandedInitiativeID;
		ResumeIndex = HandoverIndex;
		ResumeFlags = 0;
		bLeaseResume = true;
		bResumeAfterHandoff = true;
		GotoState('TurnPhase_UnitActions');
	}
	else
	{
		class'CoopTacticalKismet'.static.Send();    // ahead of the grant: the guest acts with it
		class'CoopSharedTurn'.static.SendGrant(LeaseSlot, HandedInitiativeID, HandoverIndex, LeaseEpoch);
		`log("shared turn: grant" @ LeaseEpoch @ "sent, watching player" @ LeaseSlot,, 'CoopHandoff');
		WatchingSlot = LeaseSlot;
		LogReplayJump("token grant");
		bHandingOver = true;            // ResumeReplay enters PerformingReplay before it starts playback itself
		CoopReplay().ResumeReplay();
		bHandingOver = false;
	}
}

// Guest, shared turns: the action is done. The frames that already went to the host while the guest acted are not sent
// again; the rest go here (as at a hand-over: partial history, ack), then the kismet state and "CoopTokenRelease". This
// machine watches again.
simulated state TurnPhase_CoopLeaseReturn
{
Begin:
	while (WaitingForVisualizer())
	{
		sleep(0.0);
	}
	XComTacticalController(GetALocalPlayerController()).SetInputState('Multiplayer_Inactive');
	while (AcksNeeded > 0)
	{
		sleep(0.0);    // the last streamed send waits for its ack
	}
	if (CachedHistory.GetNumGameStates() > Max(class'CoopSharedTurn'.default.FramesAtGrant, class'CoopSharedTurn'.default.StreamedFrames))
	{
		AcksNeeded = 1;
		while (!class'CoopTacticalNet'.static.SendTurnFrames(""))
		{
			sleep(0.5);
		}
		`log("token return: frames up to" @ (CachedHistory.GetNumGameStates() - 1) @ "sent to the host, waiting for its ack",, 'CoopHandoff');
		class'CoopHistoryPacer'.static.TakeOver(true);
		while (AcksNeeded > 0)
		{
			sleep(0.0);
		}
	}
	class'CoopTacticalKismet'.static.Send();    // ahead of the release: the host goes on with it
	class'CoopSharedTurn'.static.SendRelease();
	WatchingSlot = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	LogReplayJump("token return");
	bHandingOver = true;
	CoopReplay().ResumeReplay();
	bHandingOver = false;
}

// Each time this machine starts watching another machine's frames, right before the replay resumes at the newest frame:
// the replay's last frame and the history's current index. A watcher's history index follows the frame its replay shows;
// a restart that kept that index read frames past the end of the cut history (LeaveReplayForRestart). Logged ahead of
// ResumeReplay: its GotoState ends the calling state code, so nothing after it runs.
function LogReplayJump(string Why)
{
	`log("replay: watching player" @ WatchingSlot @ "after the" @ Why $ ": replay frame" @ CoopReplay().CurrentHistoryFrame
		$ ", history index" @ CachedHistory.GetCurrentHistoryIndex() @ "of" @ (CachedHistory.GetNumGameStates() - 1),, 'CoopHandoff');
}

simulated state PerformingReplay
{
	simulated event BeginState(name PreviousStateName)
	{
		local CoopReplayMgr Replay;
		local int Frame;
		local bool bEntering;

		super.BeginState(PreviousStateName);
		class'CoopTactical'.default.bEnterMissionWatching = false;
		if (!HandoffActive())
		{
			return;
		}
		if (class'CoopTactical'.static.SharedTurns())
		{
			DropQueuedBehaviorTrees();
		}
		// watch the frames the active machine sends (ResumeReplay already started playback after a handoff)
		Replay = CoopReplay();
		if (!bHandingOver && !Replay.IsInState('PlayingReplay'))
		{
			// A guest enters the mission "in replay": LoadTacticalGame synced every visualizer to the newest frame it had
			// (SyncVisualizationMgr there, while the load was processing), and the replay goes on from that frame, so the
			// frames received since then play as they do for any watcher.
			Frame = Replay.CurrentHistoryFrame;
			Replay.StartReplay(Frame);
			Replay.GotoState('PlayingReplay');
			`log("watching from frame" @ Frame,, 'CoopHandoff');
			bEntering = true;
			// the host hands this guest a turn only from now on (CoopDropWait.IsReady)
			if (class'CoopRole'.static.IsGuest())
			{
				class'CoopDropWait'.static.SendWatching();
			}
		}
		class'CoopWatchHUD'.static.WatchBegins(bEntering);
	}

	function EndReplay()
	{
		if (HandoffActive())
		{
			// A guest loads the mission already "in replay", so LoadTacticalGame never enables the visualization
			// manager, and XComMPReplayMgr.StopReplay (unlike XComReplayMgr's) does not enable it either: the guest
			// built no visuals for its own actions, its soldiers' models stayed put while their states moved
			// (@pawns, run guestvis 2026-11-18). Enable it for the turn this machine now plays; while watching,
			// the manager's own InReplay() check keeps it idle.
			VisualizationMgr.SetCurrentHistoryFrame(CachedHistory.GetNumGameStates() - 1);
			VisualizationMgr.EnableBuildVisualization();
			`log("taking over: visualization of new states enabled at frame" @ (CachedHistory.GetNumGameStates() - 1)
				$ "; history index" @ CachedHistory.GetCurrentHistoryIndex() @ "replay frame" @ CoopReplay().CurrentHistoryFrame,, 'CoopHandoff');
			// the replay stops once the visualizer is idle: a rebuild still waiting for that runs before the turn's states
			if (bVisibilityStale)
			{
				RebuildVisibility();
			}
			if (bRemoteEnded)
			{
				bRemoteEnded = false;
				GotoState('EndTacticalGame');
				return;
			}
			if (bRemoteTransfer)
			{
				bRemoteTransfer = false;
				CoopTacticalController(GetALocalPlayerController()).HostTransfer(RemoteTransferType, RemoteTransferCaptured, RemoteTransferEvac);
				RemoteTransferType = "";
				return;
			}
			bResumeAfterHandoff = true;
			GotoState('TurnPhase_UnitActions');
			return;
		}
		super.EndReplay();
	}
}

defaultproperties
{
	WatchingSlot=-1
}
