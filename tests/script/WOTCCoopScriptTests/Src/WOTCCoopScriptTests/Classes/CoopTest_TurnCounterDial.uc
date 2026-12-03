// The turn counter's dial shows the players the shared turn still waits for in a running shared turn (a guest has the
// host's count from its "CoopTokenState"), and the XCom turn number otherwise. The turn number is the highest of the
// XCom players' counts: the aliens' count does not count, and a shared turn that is over shows the turn number again.
// Break: StillToFinish ignores the host's count, or XComTurn reads the aliens' count, or Dial ignores bTurnActive.
class CoopTest_TurnCounterDial extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local array<int> Nobody;
	local array<byte> Params;

	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	XCom.PlayerTurnCount = 3;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Aliens.PlayerTurnCount = 7;
	Submit(Frame);
	ExpectInt("the XCom turn", class'CoopTurnCounter'.static.XComTurn(), 3);

	SharedTurnGuest(1);
	Params = TokenStateParams(0, Nobody,, 2);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectInt("the players still to finish on a guest", class'CoopSharedTurn'.static.StillToFinish(), 2);
	ExpectInt("the dial in a running shared turn", class'CoopTurnCounter'.static.Dial(true), 2);
	ExpectInt("the dial in a turn of one player", class'CoopTurnCounter'.static.Dial(false), 3);
	class'CoopSharedTurn'.default.bTurnActive = false;
	ExpectInt("the dial after the shared turn", class'CoopTurnCounter'.static.Dial(true), 3);
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopSharedTurn'.static.Reset();
}
