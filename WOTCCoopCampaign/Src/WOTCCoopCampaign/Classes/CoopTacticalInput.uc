//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalInput.uc
//  PURPOSE: The input class of a mission (CoopTacticalController sets it as its InputClass). In a shared turn
//           (CoopSharedTurn) the player takes back the action it confirmed without the token (a kept action) as it backs
//           out of the game's targeting: Escape or the pad's B, and a right-click on the order's soldier. Escape and B
//           first do what the game does with them in the move input (close the shot HUD, clear the waypoints, end a
//           right-button path); only then do they cancel the kept action, and the next press opens the pause menu.
//           While the machine shows another player's action (the input watches: Multiplayer_Inactive) Escape cancels
//           it too. The key's press and release both stop here when the release cancels. Everything else is the game's.
//---------------------------------------------------------------------------------------
class CoopTacticalInput extends XComTacticalInput;

var bool bCancelPressed;     // the press of the key whose release cancels the kept action stopped here

// Escape or B (Key: its name for the log) cancels the kept action: on the press, the release cancels. True when the key
// stops here.
function bool CancelKey(int ActionMask, string Key)
{
	if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_PRESS) != 0)
	{
		bCancelPressed = class'CoopSharedTurn'.static.HasKept();
		return bCancelPressed;
	}
	if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0 && bCancelPressed)
	{
		bCancelPressed = false;
		class'CoopSharedTurn'.static.CancelKept(Key);
		return true;
	}
	return false;
}

// The mouse points at the soldier of the kept action, or the cursor stands on its tile.
function bool OnKeptSoldier()
{
	local XGUnit Pointed;
	local XComGameState_Unit Unit;
	local XCom3DCursor Cursor;
	local int Kept;

	Kept = class'CoopSharedTurn'.default.PendingSource;
	Pointed = GetUnitFromInteractionInterface(GetMouseInterfaceTarget());
	if (Pointed != none && Pointed.ObjectID == Kept)
	{
		return true;
	}
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Kept));
	Cursor = XComTacticalController(Outer).GetCursor();
	return Unit != none && Cursor != none && `XWORLD.GetTileCoordinatesFromPosition(Cursor.Location) == Unit.TileLocation;
}

state ActiveUnit_Moving
{
	simulated function bool EscapeKey(int ActionMask)
	{
		if (!XComTacticalController(Outer).GetPres().GetTacticalHUD().IsMenuRaised()
			&& XComTacticalController(Outer).m_kPathingPawn.Waypoints.Length == 0 && m_fRightMouseHoldTime <= 0
			&& CancelKey(ActionMask, "Escape"))
		{
			return true;
		}
		return super.EscapeKey(ActionMask);
	}

	function bool B_Button(int ActionMask)
	{
		if (XComTacticalController(Outer).m_kPathingPawn.Waypoints.Length == 0 && CancelKey(ActionMask, "the pad's B"))
		{
			return true;
		}
		return super.B_Button(ActionMask);
	}

	// A right-click (press, then release) on the kept action's soldier: the game's move would go nowhere there.
	function bool RMouse(int ActionMask)
	{
		if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0 && m_fRightMouseHoldTime > 0
			&& !IsKeyPressed(eTBC_Waypoint) && class'CoopSharedTurn'.static.HasKept() && OnKeptSoldier())
		{
			m_fRightMouseHoldTime = 0;
			class'CoopSharedTurn'.static.CancelKept("a right-click on its soldier");
			return true;
		}
		return super.RMouse(ActionMask);
	}
}

state Multiplayer_Inactive
{
	function bool EscapeKey(int ActionMask)
	{
		if (CancelKey(ActionMask, "Escape"))
		{
			return true;
		}
		return super.EscapeKey(ActionMask);
	}
}
