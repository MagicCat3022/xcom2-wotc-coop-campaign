// The host's frame send waits for each guest by name: a guest that acknowledged it and then left does not stand in for
// another guest's missing acknowledgement.
// Break: the host counts acknowledgements, so the guest that acknowledged and left counts twice.
class CoopTest_SharedAckedGuestGone extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.default.SyncAckSlots = Ints(1, 2);
	class'CoopSharedTurn'.static.TakeSyncAck(2);
	class'CoopSharedTurn'.static.DropSlot(2);
	ExpectInts("the guests whose acknowledgement the host waits for", class'CoopSharedTurn'.default.SyncAckSlots, Ints(1));
}
