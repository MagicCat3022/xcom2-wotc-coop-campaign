// While the host lends control to player 1 for a soldier, player 1 holds it, and a request from player 2 or player 3
// gets "CoopBatonBusy" (to that player, naming the host, whose request for control comes first). The host does not
// pass it on: player 1 would give control to that player while the lend still names player 1. The same holds while
// the lend's grant waits for a save or a held batch and the host still holds control: no prompt opens, and no request
// waits for a grant that never comes.
// Break: the host passes the request on to the holder during a lend, or asks its own prompt while the grant waits.
class CoopTest_LendAnswersOthersBusy extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2, 3));
	class'CoopSession'.default.HolderSlot = 1;
	class'CoopSquadLend'.default.bLent = true;
	class'CoopSquadLend'.default.LendTo = 1;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0)));
	ExpectInts("the answer to player 2 (receiver, host)", Net.LastInts("CoopBatonBusy"), Ints(2, 0));
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(3, 0)));
	ExpectInts("the answer to player 3 (receiver, host)", Net.LastInts("CoopBatonBusy"), Ints(3, 0));
	ExpectInt("answers", Net.Count("CoopBatonBusy"), 2);
	ExpectInt("requests passed on", Net.Count("CoopBatonRequest"), 0);

	BatonPlayers(0, Ints(1, 2, 3));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantAfterFlush = true;
	class'CoopSession'.default.GrantAfterFlushTo = 1;
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0)));
	ExpectInts("the answer to player 2 while the grant waits (receiver, host)", Net.LastInts("CoopBatonBusy"), Ints(2, 0));
	ExpectInt("answers while the grant waits", Net.Count("CoopBatonBusy"), 3);
	Expect(!class'CoopBatonPrompt'.default.bOpen, "the host's prompt opened for a request during the lend");
	class'CoopSession'.default.bGrantAfterFlush = false;
	class'CoopSquadLend'.default.bLent = false;
}
