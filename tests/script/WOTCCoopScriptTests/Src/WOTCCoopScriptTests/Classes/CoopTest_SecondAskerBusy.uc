// While the holder's prompt asks about player 1's request, player 2's request gets "CoopBatonBusy" (to player 2, naming
// player 1), and the holder's yes still gives control to player 1.
// Break: CoopBatonPrompt.Ask drops a request that comes while the prompt is up, without an answer.
class CoopTest_SecondAskerBusy extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopBatonPrompt'.default.bOpen = true;
	class'CoopBatonPrompt'.default.AskingSlot = 1;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0)));
	ExpectInts("the answer to player 2 (receiver, request answered first)", Net.LastInts("CoopBatonBusy"), Ints(2, 1));

	class'CoopBatonPrompt'.static.Answer(true);
	ExpectInt("the player the grant names", Net.GrantReceiver(), 1);
}
