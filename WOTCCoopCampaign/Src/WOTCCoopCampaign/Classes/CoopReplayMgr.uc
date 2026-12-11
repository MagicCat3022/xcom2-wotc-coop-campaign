//---------------------------------------------------------------------------------------
//  FILE:    CoopReplayMgr.uc
//  PURPOSE: The PvP replay manager (watch the active machine's frames) plus one setter:
//           bInReplay is protectedwrite, and a guest must be "in replay" before the mission's
//           LoadTacticalGame picks its next phase (CoopTacticalRuleset). A hand-over starts the replay
//           without the mission's start camera (StartReplay).
//---------------------------------------------------------------------------------------
class CoopReplayMgr extends XComMPReplayMgr;

var bool bResuming;    // inside ResumeReplay: the replay starts at a hand-over in a running mission

// The base registers an (empty) ReceiveHistory delegate on the network manager, which outlives maps, and
// clears it only in Destroyed(), which does not run when a map is unloaded. A guest leaving a mission map kept
// the whole mission World alive and the next map load asserted ("World ... not cleaned up by garbage
// collection", UnGame.cpp:3107, chain CoopReplayMgr -> ReceiveHistoryDelegates; run missionend-20261112-175102).
simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	Cleanup();
}

function SetInReplay(bool bValue)
{
	bInReplay = bValue;
}

// The base's replay start gives the input to watching, which ends the targeting a player has open. A shared turn's grant
// keeps that targeting once (CoopSharedTurn.bPickerHold); the frames the replay shows are judged when they arrive.
simulated function SetInputState()
{
	if (class'CoopSharedTurn'.static.TakePickerHold())
	{
		`log("replay start: the input stays with the open targeting",, 'CoopShared');
		return;
	}
	super.SetInputState();
}

// The base's StartReplay runs X2Action_InitCamera.InitCamera, the mission's start camera: a 3 s look at the first unit
// of a local player in the history (the squad's lowest-ID soldier), the plot's start yaw (YawCameras turns the view by
// the plot's angle, or toward the objective), and the 3D cursor chained to that soldier (XCom3DCursor.MoveToUnit). A
// co-op mission starts a replay at each hand-over (ResumeReplay: a grant, a return, a handoff). There the start camera
// pulls and turns the view of a player who looks elsewhere, and a grenade's targeting (X2TargetingMethod_Grenade.Init)
// caps the cursor at its range from the chained soldier (m_fMaxChainedDistance), not from the thrower. A hand-over
// starts the replay as the base does, without that camera. The guest's mission entry (CoopTacticalRuleset
// PerformingReplay.BeginState) keeps it; a soldier selected then gets the cursor back.
simulated function ResumeReplay()
{
	bResuming = true;
	super.ResumeReplay();
}

simulated event StartReplay(int SessionStartStateIndex)
{
	local XComGameStateHistory History;

	if (!bResuming)
	{
		super.StartReplay(SessionStartStateIndex);
		ChainCursorToSelected();
		return;
	}
	bResuming = false;
	// XComMPReplayMgr.StartReplay without X2Action_InitCamera.InitCamera
	History = `XCOMHISTORY;
	StepForwardStopFrame = History.GetNumGameStates() - 1;
	StepBackwardStopFrame = SessionStartStateIndex;
	SetInputState();
	bInReplay = true;
	CurrentHistoryFrame = SessionStartStateIndex;
	History.SetCurrentHistoryIndex(CurrentHistoryFrame);
	StepReplayForward();
}

simulated function ChainCursorToSelected()
{
	local XComTacticalController PC;
	local XComUnitPawn Selected;
	local XComUnitPawnNativeBase Chained;

	PC = XComTacticalController(GetALocalPlayerController());
	Selected = (PC != none) ? PC.GetActiveUnitPawn() : none;
	if (Selected == none || PC.GetCursor() == none || PC.GetCursor().ChainedPawn == Selected)
	{
		return;
	}
	Chained = PC.GetCursor().ChainedPawn;
	PC.GetCursor().MoveToUnit(Selected, false);
	`log("replay start: the 3D cursor chained back to the selected unit" @ UnitIdOf(Selected) @ "from unit" @ UnitIdOf(Chained)
		@ "(the replay's start camera chains it to the history's first unit); now chained to unit" @ UnitIdOf(PC.GetCursor().ChainedPawn),, 'CoopHandoff');
}

static function int UnitIdOf(XComUnitPawnNativeBase Pawn)
{
	return (Pawn != none && Pawn.GetGameUnit() != none) ? Pawn.GetGameUnit().ObjectID : -1;
}
