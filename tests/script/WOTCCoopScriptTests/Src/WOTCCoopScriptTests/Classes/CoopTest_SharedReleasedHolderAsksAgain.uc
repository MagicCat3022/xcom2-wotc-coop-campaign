// A guest that gave the token back asks for it again before the host takes the turn back (an action its player
// confirmed after acting): the request joins the queue.
// Break: CoopSharedTurn.TakeRequest ignores the request of a holder whose release arrived.
class CoopTest_SharedReleasedHolderAsksAgain extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopSharedTurn'.default.Holder = 1;
	class'CoopSharedTurn'.default.ReleasedSlot = 1;
	class'CoopSharedTurn'.static.TakeRequest(1);
	ExpectInts("the queue after the released holder asked", class'CoopSharedTurn'.default.Queue, Ints(1));
}
