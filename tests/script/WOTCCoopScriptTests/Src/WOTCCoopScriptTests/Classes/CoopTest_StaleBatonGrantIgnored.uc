// The host receives a grant to itself from player 1, who holds control by the host's records but whose connection is
// closed. The host does not take control from it: the game that sent it is not counted.
// Control: CoopTest_GuestBatchWaitsForHandOver, a grant from a live giver.
// Break: CoopSession takes a grant without asking whether its giver is live.
class CoopTest_StaleBatonGrantIgnored extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(2));
	class'CoopSession'.default.HolderSlot = 1;
	class'CoopSession'.default.BatonEpoch = 1;
	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(2, 0, 1));
	ExpectInt("baton epoch", class'CoopSession'.default.BatonEpoch, 1);
	Expect(!class'CoopSession'.default.bHasBaton, "the host took a grant from a player that is not live");
	Expect(!class'CoopSession'.default.bGrantPending, "the host waits for a grant from a player that is not live");
}
