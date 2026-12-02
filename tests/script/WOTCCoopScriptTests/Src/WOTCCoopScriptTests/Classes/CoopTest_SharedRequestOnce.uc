// A player who waits for the token, or holds it, does not join the queue again: one request gives one action.
// Break: CoopSharedTurn.TakeRequest adds a slot that is in the queue already, or the holder's.
class CoopTest_SharedRequestOnce extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.default.Holder = 2;
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.TakeRequest(2);
	ExpectInts("the queue after two requests of player 1 and one of the holder", class'CoopSharedTurn'.default.Queue, Ints(1));
}
