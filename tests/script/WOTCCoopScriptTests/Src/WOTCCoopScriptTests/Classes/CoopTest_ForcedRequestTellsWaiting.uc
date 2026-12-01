// A forced request (the host's take) goes before a guest's request that waits for the holder's edit screen: the waiting
// guest gets "CoopBatonBusy" (to it, naming the host) and may ask again.
// Break: the forced request replaces the waiting one without an answer: that guest's Ask button stays hidden.
class CoopTest_ForcedRequestTellsWaiting extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(1);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantRequested = true;
	class'CoopSession'.default.RequestFromSlot = 2;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(0, 1)));
	ExpectInts("the answer to player 2 (receiver, player first)", Net.LastInts("CoopBatonBusy"), Ints(2, 0));
	ExpectInt("the player the grant names", Net.GrantReceiver(), 0);
}
