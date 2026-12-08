// The host takes a guest that withdrew its request out of the queue; the other players keep their places.
// Break: CoopSharedTurn.HostCommand ignores "CoopTokenWithdraw", or takes another player out.
class CoopTest_SharedWithdrawLeavesQueue extends CoopScriptTest;

function Run()
{
	local array<byte> NoParams;

	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.static.TakeRequest(2);
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.HostCommand("CoopTokenWithdraw", 2, NoParams, none);
	ExpectInts("the queue after player 2 withdrew", class'CoopSharedTurn'.default.Queue, Ints(1));
}
