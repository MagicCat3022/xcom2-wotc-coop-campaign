// While the host holds its batches (a campaign send or a guest's load, CoopRoster.HoldMerges), a guest's grant to
// another guest waits with the giver's batches it relays, and goes on once the hold ends, so the receiver's wait
// (GrantResyncSeconds) never counts the hold.
// Break: the host passes the grant on under the hold: the receiver waits for batches the hold keeps back, and resyncs.
class CoopTest_PassOnWaitsForHeldBatch extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 1;
	class'CoopTacticalNet'.default.CampaignAckSlots = Ints(1);

	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(2, 2, 1));
	ExpectInt("grants passed on under the hold", Net.Count("CoopBatonGrant"), 0);

	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	Session.TryAcceptGrant();
	ExpectInt("the player the passed grant names", Net.GrantReceiver(), 2);
}
