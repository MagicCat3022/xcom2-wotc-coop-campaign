// A guest's answer to another guest's request reaches only the host: the host passes it on as it came, and does not
// act on it.
// Break: the host drops an answer that names another player.
class CoopTest_AnswerPassedOn extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.bRequestSent = true;

	Session.OnRemoteCommand("CoopBatonDenied", IntParams(Ints(2, -1)));
	ExpectInts("the answer passed on", Net.LastInts("CoopBatonDenied"), Ints(2, -1));
	Expect(class'CoopSession'.default.bRequestSent, "the host took player 2's answer as its own");
}
