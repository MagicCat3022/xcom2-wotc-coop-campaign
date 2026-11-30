// The host's Start without them ends a launch wait as its time limit does: the host plays the guest's soldiers until the
// guest watches the mission, CoopLink stops waiting for the mission's guests, and the host is told with the guest's name
// once.
// Break: CoopDropWait.StartWithoutAll leaves the launch wait running, leaves CoopLink.WaitUntil ahead, or the toast is
// missing or names the guest twice.
class CoopTest_LaunchWaitStartWithout extends CoopScriptTest;

function Run()
{
	HostInMission();
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1), int(class'CoopLink'.default.WaitForGuestsSeconds));
	class'CoopLink'.default.WaitUntil = class'CoopLink'.static.Now() + class'CoopLink'.default.WaitForGuestsSeconds;

	class'CoopDropWait'.static.StartWithoutAll();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the launch wait goes on after Start without them");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 0);
	Expect(class'CoopLink'.default.WaitUntil <= class'CoopLink'.static.Now(), "CoopLink waits for the mission's guests until "
		$ class'CoopLink'.default.WaitUntil $ ", now " $ class'CoopLink'.static.Now());
	ExpectText("toasts", Toasts(), "You play Player 2's soldiers until they are back");
}
