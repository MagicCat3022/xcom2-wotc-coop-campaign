// The turn counter's dial shows the players the shared turn still waits for in a running shared turn (a guest has the
// host's count from its "CoopTokenState"), and no number otherwise: in a turn of one player nothing counts down, so the
// dial is empty ("-" in the counter's log line), and so it is in a shared turn that is over.
// Break: StillToFinish ignores the host's count, Dial shows the XCom turn number in a turn of one player, or Dial ignores
// bTurnActive.
class CoopTest_TurnCounterDial extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	Params = TokenStateParams(0, Nobody,, 2);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectInt("the players still to finish on a guest", class'CoopSharedTurn'.static.StillToFinish(), 2);
	ExpectStr("the dial in a running shared turn", class'CoopTurnCounter'.static.Dial(true), "2");
	ExpectStr("the dial in a turn of one player", class'CoopTurnCounter'.static.Dial(false), "");
	ExpectStr("the log line of a turn of one player", class'CoopTurnCounter'.static.Describe("YOUR TURN", "Bob watches", class'CoopTurnCounter'.static.Dial(false)),
		"YOUR TURN / Bob watches / -");
	ExpectStr("the log line of a shared turn", class'CoopTurnCounter'.static.Describe("SHARED TURN", "Players not ready", class'CoopTurnCounter'.static.Dial(true)),
		"SHARED TURN / Players not ready / 2");
	class'CoopSharedTurn'.default.bTurnActive = false;
	ExpectStr("the dial after the shared turn", class'CoopTurnCounter'.static.Dial(true), "");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopSharedTurn'.static.Reset();
}
