// While the holder's control is promised to player 2 (it said yes in an edit screen), player 3's request gets
// "CoopBatonBusy" (to player 3, naming player 2); no prompt opens and the promise stands.
// Break: the holder asks about player 3's request as usual: a yes there gives control to player 3, and player 2 waits for
// a grant that never comes.
class CoopTest_PromisedControlBusy extends CoopScriptTest;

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
	class'CoopBatonPrompt'.default.AskingSlot = 2;    // the prompt last asked about player 2

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(3, 0, 1)));
	ExpectInts("the answer to player 3 (receiver, player promised control)", Net.LastInts("CoopBatonBusy"), Ints(3, 2));
	ExpectInt("grants", Net.Count("CoopBatonGrant"), 0);
	ExpectInt("the player promised control", class'CoopSession'.default.RequestFromSlot, 2);
	ExpectInt("the player the prompt asked about", class'CoopBatonPrompt'.default.AskingSlot, 2);
}
