// A guest that never loaded the mission has the launch wait only (CoopLink.WaitForGuestsSeconds, from the host's reopen):
// when it leaves while it loads the mission map, its soldiers wait for it the rest of that time and no more, and then the
// host plays them without a Take over. The host's status line shows "<name> is loading, their soldiers are yours in ..." during the
// wait. The test moves the wait's end back by WaitForGuestsSeconds in place of waiting that long.
// Break: CoopDropWait.GuestLeft gives a guest that never loaded the mission the drop wait (ReconnectSeconds, 600 s),
// Tick does not end a launch wait at its time limit, or the line does not say the guest loads the mission.
class CoopTest_LaunchWaitOnly extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	Roster = new class'CoopRoster';
	HostInMission();
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1), int(class'CoopLink'.default.WaitForGuestsSeconds));
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	RollCallUnanswered();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host stopped waiting for the guest when it left during the load");
	Expect(class'CoopDropWait'.static.SecondsLeft(1) <= 120, "seconds the host waits: " $ class'CoopDropWait'.static.SecondsLeft(1)
		$ ", expected the launch wait's 120 at most");
	ExpectText("status line", class'CoopStatusLine'.static.Text(), "Player 2 is loading, their soldiers are yours in");

	class'CoopDropWait'.default.AwaitUntil[1] -= int(class'CoopLink'.default.WaitForGuestsSeconds);
	class'CoopDropWait'.static.Tick();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the wait goes on past the launch wait's time limit");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 0);
	ExpectText("toasts", Toasts(), "Player 2 did not load the mission in time");
}
