// The loading screen's button: Cancel during a join, Stop waiting while the host is gone, and no button while the
// host launches a mission or returns to the Avenger (the guest has nothing to stop there).
// Break: CoopMissionLoading.StopLabel gives a launch a button, or names a join's button Stop waiting.
class CoopTest_LoadingStopLabel extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bJoin = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	ExpectStr("a join", class'CoopMissionLoading'.static.StopLabel(), "Cancel");
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = true;
	ExpectStr("the host left", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
	class'CoopMissionLoading'.default.bHostLeft = false;
	ExpectStr("a launch", class'CoopMissionLoading'.static.StopLabel(), "");
}
