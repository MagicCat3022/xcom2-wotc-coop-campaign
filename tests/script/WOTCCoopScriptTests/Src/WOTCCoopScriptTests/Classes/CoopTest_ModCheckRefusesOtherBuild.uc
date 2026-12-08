// A partner with our mods on another build of this mod does not match: the comparison (CoopModCheck.Compare) answers
// no, and its difference names the partner's build ("-") and ours ("+"), which the refusal dialog and the host's toast
// show.
// Break: CoopModCheck.CheckedList leaves this mod's build out of the list both ends compare.
class CoopTest_ModCheckRefusesOtherBuild extends CoopScriptTest;

function Run()
{
	local CoopModCheck Check;

	class'CoopModCheck'.default.TestAnswerDelay = 0;
	class'CoopJoin'.default.JoinNonce = 7;
	Check = new class'CoopModCheck';
	Check.Incoming = class'CoopModCheck'.static.LocalMods();
	Check.Incoming.AddItem("WOTCCoopCampaign build 0badc0de");
	Check.Incoming.AddItem(class'CoopModCheck'.const.CHL_PREFIX $ class'CoopChl'.static.VersionText());
	Check.IncomingExpected = Check.Incoming.Length;
	Check.Compare();
	Expect(!class'CoopModCheck'.default.bMatch, "a partner on another build matched");
	ExpectStr("the difference", class'CoopModCheck'.default.LastDiff,
		" -WOTCCoopCampaign build 0badc0de +WOTCCoopCampaign build " $ class'CoopBuildInfo'.const.BUILD_ID);
}
