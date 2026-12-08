// A partner with our mods and our build of this mod on another version of the Community Highlander does not match: the
// comparison (CoopModCheck.Compare) answers no, its difference holds both versions, and the guest's refusal screen
// (CoopModsScreen, CoopJoin.ChlLine) and the host's toast (CoopRoster.RefusalText) name both.
// Break: CoopModCheck.CheckedList leaves the CHL version out, or ChlLine or RefusalText swap the two versions.
class CoopTest_ModCheckRefusesOtherChl extends CoopScriptTest;

function Run()
{
	local CoopModCheck Check;
	local array<string> HostHas, YouHave;
	local string Mine;

	Mine = class'CoopChl'.static.VersionText();
	class'CoopModCheck'.default.TestAnswerDelay = 0;
	class'CoopJoin'.default.JoinNonce = 7;
	Check = new class'CoopModCheck';
	Check.Incoming = class'CoopModCheck'.static.LocalMods();
	Check.Incoming.AddItem(class'CoopModCheck'.const.BUILD_PREFIX $ class'CoopBuildInfo'.const.BUILD_ID);
	Check.Incoming.AddItem("X2WOTCCommunityHighlander version 1.31.0");
	Check.IncomingExpected = Check.Incoming.Length;
	Check.Compare();
	Expect(!class'CoopModCheck'.default.bMatch, "a partner on another CHL version matched");
	ExpectStr("the difference", class'CoopModCheck'.default.LastDiff,
		" -X2WOTCCommunityHighlander version 1.31.0 +X2WOTCCommunityHighlander version" @ Mine);

	class'CoopJoin'.static.SplitDiff(class'CoopModCheck'.default.LastDiff, HostHas, YouHave);
	ExpectStr("the guest's sentence", class'CoopJoin'.static.ChlLine(class'CoopJoin'.static.TakeChl(HostHas),
		class'CoopJoin'.static.TakeChl(YouHave)), "Your X2WOTCCommunityHighlander is version" @ Mine
		$ ", the host's is version 1.31.0. Both players need the same version.");
	ExpectInt("mods listed after the versions", HostHas.Length + YouHave.Length, 0);
	ExpectStr("the host's toast", class'CoopRoster'.static.RefusalText("Ann", class'CoopModCheck'.default.LastDiff),
		"Ann's mods differ: join refused (X2WOTCCommunityHighlander version" @ Mine $ ", yours 1.31.0)");
}
