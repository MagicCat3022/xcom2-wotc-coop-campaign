// A guest that leaves the mission leaves the shared turn's queue and ready players, and the host learns whether it
// held the token (the host then takes the turn back).
// Break: CoopSharedTurn.DropSlot keeps the slot in the queue or in the ready players, or reports a wrong holder.
class CoopTest_SharedGoneGuestLeavesTurn extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;

	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.static.TakeRequest(2);
	class'CoopSharedTurn'.static.TakeRequest(0);
	class'CoopSharedTurn'.static.MarkReady(1);
	Expect(!class'CoopSharedTurn'.static.DropSlot(2), "player 2 waited for the token, but its drop says it held it");
	Expect(!class'CoopSharedTurn'.static.DropSlot(1), "player 1 was ready, but its drop says it held the token");
	ExpectInts("the queue after players 1 and 2 left", class'CoopSharedTurn'.default.Queue, Ints(0));
	ExpectInts("the ready players after players 1 and 2 left", class'CoopSharedTurn'.default.ReadySlots, Nobody);
	class'CoopSharedTurn'.default.Holder = 2;
	Expect(class'CoopSharedTurn'.static.DropSlot(2), "player 2 held the token, but its drop says it did not");
}
