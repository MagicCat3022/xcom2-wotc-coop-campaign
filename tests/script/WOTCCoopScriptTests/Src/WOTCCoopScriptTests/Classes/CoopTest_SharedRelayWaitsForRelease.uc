// 3-4 players: the host relays the frames a guest streams while it holds the shared-turn token only after the guest
// returned the token or dropped, once per lease. A relay sent while the holder acts reaches the holder itself.
// Break: CoopTacticalNet.RelayGuestFrames queues the relay without asking whether a guest acts.
class CoopTest_SharedRelayWaitsForRelease extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.default.bRelayPending = false;
	class'CoopTacticalNet'.default.bRelayDeferred = false;
	class'CoopSharedTurn'.default.Holder = 1;
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_HELD;
	class'CoopTacticalNet'.static.RelayGuestFrames();
	class'CoopTacticalNet'.static.RelayGuestFrames();
	Expect(!class'CoopTacticalNet'.default.bRelayPending && class'CoopTacticalNet'.default.RelayAckSlots.Length == 0,
		"the host relayed a guest's frames to every guest while that guest held the token");
	class'CoopTacticalNet'.static.ReleaseRelay();
	Expect(class'CoopTacticalNet'.default.bRelayPending && class'CoopTacticalNet'.default.RelayAckSlots.Length == 2,
		"the host did not relay the frames of the guest that returned the token to both guests");
	class'CoopTacticalNet'.default.bRelayPending = false;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.static.ReleaseRelay();
	Expect(!class'CoopTacticalNet'.default.bRelayPending, "the host relayed the same frames a second time");
	class'CoopSharedTurn'.default.Holder = class'CoopSharedTurn'.const.NOBODY;
	class'CoopTacticalNet'.static.RelayGuestFrames();
	Expect(class'CoopTacticalNet'.default.bRelayPending, "the host held back the frames of a guest that held no token");
}
