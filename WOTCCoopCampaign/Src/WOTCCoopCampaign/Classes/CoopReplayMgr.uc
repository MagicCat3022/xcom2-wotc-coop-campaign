//---------------------------------------------------------------------------------------
//  FILE:    CoopReplayMgr.uc
//  PURPOSE: The PvP replay manager (watch the active machine's frames) plus one setter:
//           bInReplay is protectedwrite, and a guest must be "in replay" before the mission's
//           LoadTacticalGame picks its next phase (CoopTacticalRuleset).
//---------------------------------------------------------------------------------------
class CoopReplayMgr extends XComMPReplayMgr;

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

// The base's StartReplay runs X2Action_InitCamera.InitCamera, which chains the 3D cursor (XCom3DCursor.MoveToUnit) to
// the first unit of a local player in the history: the squad's lowest-ID soldier. A co-op mission starts a replay at
// each hand-over (CoopTacticalRuleset: a grant, a return, a handoff), and a shared turn keeps the selected soldier while
// this machine watches, so nothing selects it again and the cursor stays chained to that first soldier. A grenade's
// targeting (X2TargetingMethod_Grenade.Init) caps the cursor at its range from the chained soldier
// (m_fMaxChainedDistance, ProcessChainedDistance), not from the thrower: the aim stopped on a circle around another
// soldier, off and short of where the player pointed. Chain the cursor back to the selected soldier.
simulated event StartReplay(int SessionStartStateIndex)
{
	local XComTacticalController PC;
	local XComUnitPawn Selected;
	local XComUnitPawnNativeBase Chained;

	super.StartReplay(SessionStartStateIndex);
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
