// While this player follows another one, the Control box hides its ask button (the follower's game screens take no
// clicks); the follow bar's control button shows under the same baton state.
// Break: CoopBatonPanel.AskShown leaves out the follow check.
class CoopTest_FollowHidesAsk extends CoopScriptTest;

function Run()
{
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.default.bRequestQueued = false;
	class'CoopFollow'.default.bFollowing = false;
	Expect(class'CoopBatonPanel'.static.AskShown(), "no ask button without following");

	class'CoopFollow'.default.bFollowing = true;
	Expect(!class'CoopBatonPanel'.static.AskShown(), "the Control box shows its ask button while following");
	Expect(class'CoopBatonPanel'.static.CanAsk(), "the follow bar's control button hides while following");
	class'CoopFollow'.default.bFollowing = false;
}
