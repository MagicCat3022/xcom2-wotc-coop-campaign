// The host passes each answer to a request on to every guest: a guest acts only on the answers that name it.
// Break: a guest takes an answer to another player's request as its own (it may ask again while its request waits).
class CoopTest_AnswerForOtherIgnored extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(1);
	class'CoopSession'.default.bRequestSent = true;

	Session.OnRemoteCommand("CoopBatonNotMine", IntParams(Ints(2, 0)));
	Expect(class'CoopSession'.default.bRequestSent, "player 1 took the answer to player 2 as its own");
}
