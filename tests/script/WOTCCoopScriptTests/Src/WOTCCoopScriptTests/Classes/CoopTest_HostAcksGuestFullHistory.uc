// A guest's partial history that the host cannot apply (its base is stale) comes again as a whole history, the engine's
// own resend. The host treats it like the partial history: it acknowledges it to the sender, whose handoff waits for
// the ack, and relays it to the guests, whose pending switch waits for the relay.
// Break: CoopTacticalNet.OnReceiveHistory does nothing for a history that reaches the host.
class CoopTest_HostAcksGuestFullHistory extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopTacticalNet Listener;

	Net = TestNet();
	SharedTurnHost(Ints(1, 2));
	class'CoopTacticalNet'.default.bRelayPending = false;
	class'CoopTacticalNet'.default.bRelayDeferred = false;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	Listener = new class'CoopTacticalNet';
	Listener.OnReceiveHistory(`XCOMHISTORY, `XEVENTMGR);
	ExpectInt("history acks the host sent to the sender", Net.Count("CoopHistoryAck"), 1);
	Expect(class'CoopTacticalNet'.default.bRelayPending, "the host did not relay the guest's frames to the guests");
}
