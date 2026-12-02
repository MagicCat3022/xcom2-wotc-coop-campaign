// The host starts the show wait of a shared turn only once the relay of a guest's frames is out and acknowledged.
// Break: CoopSharedTurn.ShowWaitDue drops the check that a relay is in flight.
class CoopTest_SharedShowWaitFollowsRelay extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.default.bShownNeeded = true;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.default.bRelayPending = true;
	Expect(!class'CoopSharedTurn'.static.ShowWaitDue(), "the show wait started while a relay was queued");
	class'CoopTacticalNet'.default.bRelayPending = false;
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(1, 2);
	Expect(!class'CoopSharedTurn'.static.ShowWaitDue(), "the show wait started while guests had not acknowledged the relay");
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	Expect(class'CoopSharedTurn'.static.ShowWaitDue(), "the show wait did not start after every guest acknowledged the relay");
}
