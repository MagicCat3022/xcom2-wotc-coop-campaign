// The loading screen's button: Cancel during a join, Stop waiting while the host is gone, and Stop waiting once a
// launch or a return to the Avenger has taken 2 minutes (a host whose game crashed there never comes back).
// Break: CoopMissionLoading.StopLabelAt gives a launch a button before STOP_SECONDS or none from it on, or names a join's
// button Stop waiting.
class CoopTest_LoadingStopLabel extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bJoin = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	ExpectStr("a join", class'CoopMissionLoading'.static.StopLabelAt(0), "Cancel");
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = true;
	ExpectStr("the host left", class'CoopMissionLoading'.static.StopLabelAt(0), "Stop waiting");
	class'CoopMissionLoading'.default.bHostLeft = false;
	ExpectStr("a launch or a return at 1:59", class'CoopMissionLoading'.static.StopLabelAt(119), "");
	ExpectStr("a launch or a return at 2:00", class'CoopMissionLoading'.static.StopLabelAt(120), "Stop waiting");
}
