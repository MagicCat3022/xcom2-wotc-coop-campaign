// The host's take came while the holder's prompt about player 2 was up, and waits for the holder's edit screen: the
// holder's yes then answers player 2 with "CoopBatonBusy" (naming the host), and control stays promised to the host.
// Break: the yes promises control to player 2 instead, and the host loses its Take control button.
class CoopTest_PromptYesAfterTake extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(1);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantRequested = true;
	class'CoopSession'.default.RequestFromSlot = 0;
	class'CoopBatonPrompt'.default.bOpen = true;
	class'CoopBatonPrompt'.default.AskingSlot = 2;

	class'CoopBatonPrompt'.static.Answer(true);
	ExpectInts("the answer to player 2 (receiver, player first)", Net.LastInts("CoopBatonBusy"), Ints(2, 0));
	ExpectInt("grants", Net.Count("CoopBatonGrant"), 0);
	ExpectInt("the player promised control", class'CoopSession'.default.RequestFromSlot, 0);
}
