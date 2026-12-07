// A guest who dropped keeps its soldiers with no time limit: an hour on they still wait for it, the host does not play
// them and is not told to. The host's status line says how long the guest has been away. The test moves the wall clock
// an hour on in place of waiting that long.
// Break: CoopDropWait.Tick ends a drop wait after a time (a time limit is back), the soldiers go to the host without its
// Take over now, or CoopDropWait.Line gives a time left in place of the time away.
class CoopTest_DropWaitNoTimeLimit extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	DropGuestInMission(1);
	class'CoopMissionLoading'.default.TestClock += 3631;
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended an hour after the drop");
	ExpectInt("who gives orders to the away guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	ExpectText("status line an hour after the drop", class'CoopStatusLine'.static.Text(),
		"Player 2 dropped 1:00:31 ago. Their soldiers wait for them.");
	Expect(InStr(Toasts(), "you play for them") == INDEX_NONE, "toasts an hour after the drop: " $ Toasts());
	class'CoopMissionLoading'.default.bTestClock = false;
}
