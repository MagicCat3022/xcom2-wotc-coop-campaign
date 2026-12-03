// The turn counter's dial counts the connected players who have not pressed End Turn in a running shared turn, and the
// XCom turn number otherwise. The turn number is the highest of the XCom players' counts: the aliens' count does not
// count, and a shared turn that is over shows the turn number again.
// Break: StillToFinish counts the ready players, or XComTurn reads the aliens' count, or Dial ignores bTurnActive.
class CoopTest_TurnCounterDial extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;

	ThreeConnected();
	class'CoopSharedTurn'.default.ReadySlots.Length = 0;
	class'CoopSharedTurn'.default.ReadySlots.AddItem(1);
	ExpectInt("players still to finish with player 1 ready", class'CoopTurnCounter'.static.StillToFinish(), 2);
	class'CoopSharedTurn'.default.ReadySlots.AddItem(0);
	class'CoopSharedTurn'.default.ReadySlots.AddItem(2);
	ExpectInt("players still to finish with all ready", class'CoopTurnCounter'.static.StillToFinish(), 0);
	class'CoopRoster'.default.PlayerStates[2] = class'CoopRoster'.const.PS_LEFT;
	class'CoopSharedTurn'.default.ReadySlots.Length = 0;
	ExpectInt("players still to finish when player 2 left", class'CoopTurnCounter'.static.StillToFinish(), 2);

	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	XCom.PlayerTurnCount = 3;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Aliens.PlayerTurnCount = 7;
	Submit(Frame);
	ExpectInt("the XCom turn", class'CoopTurnCounter'.static.XComTurn(), 3);

	class'CoopSharedTurn'.default.bTurnActive = true;
	ExpectInt("the dial in a running shared turn", class'CoopTurnCounter'.static.Dial(true), 2);
	ExpectInt("the dial in a turn of one player", class'CoopTurnCounter'.static.Dial(false), 3);
	class'CoopSharedTurn'.default.bTurnActive = false;
	ExpectInt("the dial after the shared turn", class'CoopTurnCounter'.static.Dial(true), 3);
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRoster'.default.PlayerStates.Length = 0;
}

// This machine is player 0 of a campaign with players 1 and 2 connected.
static function ThreeConnected()
{
	local int Slot;

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	for (Slot = 1; Slot <= 2; Slot++)
	{
		class'CoopRoster'.default.PlayerStates[Slot] = class'CoopRoster'.const.PS_CONNECTED;
	}
}
