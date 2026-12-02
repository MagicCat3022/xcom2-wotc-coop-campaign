// A guest who presses End Turn while it waits for the token asks for nothing any more, so its next action asks again.
// Break: CoopSharedTurn.PressReady keeps the guest's request.
class CoopTest_SharedGuestReadyEndsRequest extends CoopScriptTest;

function Run()
{
	SharedTurnGuest(1);
	class'CoopSharedTurn'.static.RequestToken();
	class'CoopSharedTurn'.static.PressReady();
	Expect(!class'CoopSharedTurn'.default.bRequested, "player 1 still asks for the token after it pressed End Turn");
}
