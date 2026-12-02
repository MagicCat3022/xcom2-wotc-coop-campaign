// The host lent control to player 1, which holds it. The ack of that grant comes from a connection that closed (its roll
// call has not ended): the host does not ask for control back. The ack of a live guest does.
// Break: CoopSquadLend.Acked asks for control back without asking whether the lent guest is live.
class CoopTest_LendAckFromClosedGuestIgnored extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(0, Ints(1));
	class'CoopSession'.default.HolderSlot = 1;
	class'CoopSession'.default.bRequestSent = false;
	class'CoopSquadLend'.default.bLent = true;
	class'CoopSquadLend'.default.LendTo = 1;
	class'CoopSquadLend'.default.bAskedBack = false;

	class'CoopRole'.default.ClosedSlots = Ints(1);
	class'CoopSquadLend'.static.Acked();
	ExpectInt("requests for control back from a guest that is not live", Net.Count("CoopBatonRequest"), 0);

	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopSquadLend'.static.Acked();
	ExpectInt("requests for control back from a live guest", Net.Count("CoopBatonRequest"), 1);
	class'CoopSquadLend'.default.bLent = false;
	class'CoopSquadLend'.default.bAskedBack = false;
	class'CoopSession'.default.bRequestSent = false;
}
