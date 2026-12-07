// A guest that never loaded the mission has the launch wait, with no time limit: when it leaves while it loads the
// mission map, its soldiers stay in that wait (the host's button is Start without them, not Take over now), and ten
// minutes on they still wait for it. The host's status line says the guest loads the mission and for how long. The test
// moves the wall clock on in place of waiting that long.
// Break: CoopDropWait.GuestLeft gives a guest that never loaded the mission the drop wait, Tick ends a launch wait after
// a time (the old WaitForGuestsSeconds limit), or the line does not say the guest loads the mission.
class CoopTest_LaunchWaitNoTimeLimit extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	Roster = new class'CoopRoster';
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	HostInMission();
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	RollCallUnanswered();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host stopped waiting for the guest when it left during the load");
	ExpectInt("the wait after the guest left during the load (1 = launch, 2 = drop)",
		class'CoopDropWait'.default.AwaitKind[1], class'CoopDropWait'.const.KIND_LAUNCH);

	class'CoopMissionLoading'.default.TestClock += 600;
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the launch wait ended ten minutes on");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	ExpectText("status line", class'CoopStatusLine'.static.Text(), "Player 2 is loading the mission (10:00 so far)");
	class'CoopMissionLoading'.default.bTestClock = false;
}
