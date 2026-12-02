// The host grants the shared-turn token again only after the relay of a guest's frames reached every guest: a queued
// relay and a relay with acknowledgements missing both hold the grant.
// Break: CoopSharedTurn.GrantWaits drops the check that a relay is in flight.
class CoopTest_SharedGrantWaitsForRelay extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.default.SyncedFrames = class'CoopSharedTurn'.static.Frames();
	class'CoopTacticalNet'.default.bRelayPending = true;
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(1, 2);
	Expect(class'CoopSharedTurn'.static.GrantWaits(), "the host granted the token while a relay was queued");
	class'CoopTacticalNet'.default.bRelayPending = false;
	Expect(class'CoopSharedTurn'.static.GrantWaits(), "the host granted the token while guests had not acknowledged the relay");
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	Expect(!class'CoopSharedTurn'.static.GrantWaits(), "the host held the token after every guest acknowledged the relay");
}
