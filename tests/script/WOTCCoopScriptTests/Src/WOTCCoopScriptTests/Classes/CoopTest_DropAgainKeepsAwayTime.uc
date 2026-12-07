// A guest that drops again while it loads the mission, before it watches it, keeps the drop wait it has and its time
// away: the host's line counts from the first drop. The test moves the wall clock 5 minutes on in place of waiting.
// Break: CoopDropWait.GuestLeft starts a new drop wait for a guest already in one (the time away starts again at 0:00).
class CoopTest_DropAgainKeepsAwayTime extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	Roster = new class'CoopRoster';
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	DropGuestInMission(1);
	class'CoopMissionLoading'.default.TestClock += 300;
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	RollCallUnanswered();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended when the guest dropped again while it loads");
	ExpectInt("seconds the guest has been away after the second drop", class'CoopDropWait'.static.GoneFor(1), 300);
	class'CoopMissionLoading'.default.bTestClock = false;
}
