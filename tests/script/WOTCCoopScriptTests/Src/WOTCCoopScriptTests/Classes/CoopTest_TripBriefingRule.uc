// A launch and the way back show the game's drop-ship briefing (CoopMissionLoading.Briefs); a join, a wait for a host
// that left and a launch whose trip to the mission map failed show the loading screen's box, which says what happened
// and what the player can do, and the failed launch's box names the operation.
// Break: Briefs keeps the briefing over a failed trip (its line "The mission did not load." and its hint never show),
// or shows it for a join.
class CoopTest_TripBriefingRule extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bReturn = false;
	class'CoopMissionLoading'.default.TripFailure = "";
	class'CoopMissionLoading'.default.BriefOp = "Operation Test";
	Expect(class'CoopMissionLoading'.static.Briefs(), "a launch shows the drop-ship briefing");
	class'CoopMissionLoading'.default.bReturn = true;
	Expect(class'CoopMissionLoading'.static.Briefs(), "the way back shows the return flight");
	class'CoopMissionLoading'.default.bReturn = false;
	class'CoopMissionLoading'.default.TripFailure = "the map Plot_X does not exist";
	Expect(!class'CoopMissionLoading'.static.Briefs(), "a failed launch shows the box");
	ExpectStr("the failed launch's line under the title", class'CoopMissionLoading'.static.Subtitle(), "Operation Test");
	class'CoopMissionLoading'.default.TripFailure = "";
	class'CoopMissionLoading'.default.bJoin = true;
	Expect(!class'CoopMissionLoading'.static.Briefs(), "a join shows the box");
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = true;
	Expect(!class'CoopMissionLoading'.static.Briefs(), "a wait for a host that left shows the box");
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bActive = false;
}
