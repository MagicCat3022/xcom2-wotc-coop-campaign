// A player who presses End Turn in a shared turn is ready and leaves the queue: the token does not go to a player who
// is done.
// Break: CoopSharedTurn.MarkReady leaves the slot in the queue, or does not add it to the ready players.
class CoopTest_SharedReadyLeavesQueue extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.TakeRequest(0);
	class'CoopSharedTurn'.static.MarkReady(1);
	ExpectInts("the queue after player 1 pressed End Turn", class'CoopSharedTurn'.default.Queue, Ints(0));
	ExpectInts("the ready players", class'CoopSharedTurn'.default.ReadySlots, Ints(1));
}
