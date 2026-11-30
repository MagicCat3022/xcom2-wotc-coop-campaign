// The host's Take over now ends a drop wait at once, also while the guest is back but still loads the mission: the host
// plays that guest's soldiers until the guest watches the mission again, then the guest plays them, and the host is told.
// Break: CoopDropWait.GuestPlays counts a connected guest that still loads (the turn goes to it again in place of the host),
// TakeOverAll leaves the wait running, or no toast tells the host.
class CoopTest_DropWaitTakeOver extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;
	local CoopRoster Roster;

	Listener = new class'CoopDropWait';
	Roster = new class'CoopRoster';
	DropGuestInMission(1);
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended while the guest loads the mission");

	class'CoopDropWait'.static.TakeOverAll();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the wait goes on after Take over now");
	ExpectInt("who gives orders to the loading guest's soldiers after Take over now", class'CoopRole'.static.ControllerOf(1), 0);
	ExpectText("toasts", Toasts(), "You play Player 2's soldiers until Player 2 is back");

	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	Listener.OnRemoteCommand("CoopLoaded", IntParam(1));
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	ExpectInt("who gives orders to the guest's soldiers once it watches the mission", class'CoopRole'.static.ControllerOf(1), 1);
}
