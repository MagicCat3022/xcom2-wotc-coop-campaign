// A follower that gets control stops following at its next tick and tells the player why.
// Break: CoopFollow.StopWhy does not check the baton.
class CoopTest_FollowBatonStops extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopSession'.default.bHasBaton = false;
	class'CoopFollow'.default.bFollowing = false;
	class'CoopFollow'.static.Start(1);

	class'CoopSession'.default.bHasBaton = true;
	class'CoopFollow'.static.FollowerTick();
	Expect(!class'CoopFollow'.static.IsFollowing(), "still following with control");
	ExpectStr("toasts", Toasts(), "Stopped following: you have command");
	class'CoopSession'.default.bHasBaton = false;
	class'CoopRoster'.default.Toasts.Length = 0;
}
