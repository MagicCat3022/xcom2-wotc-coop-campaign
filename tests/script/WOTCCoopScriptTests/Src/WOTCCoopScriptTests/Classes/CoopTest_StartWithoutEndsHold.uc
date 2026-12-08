// Shared turns: the host's Start without them ends the hold of the first turn for a guest that is connected and loads
// the map: the guest no longer holds the turn, and the host plays its soldiers from the press, not before it and not
// by a timer while the guest still loads. Once the guest watches the mission its soldiers are its own again.
// Break: CoopDropWait.OnItsWay still holds a guest whose wait the host ended (the press does not start the turn),
// NotOnItsWay gives another reason, or CoopDropWait.Tick keeps the guest's soldiers with the host once it watches.
class CoopTest_StartWithoutEndsHold extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;
	local CoopRoster Roster;

	HostInMission();
	class'CoopLink'.default.MissionSlots = Ints(1);
	class'CoopLink'.default.WaitUntil = class'CoopLink'.static.Now() + class'CoopLink'.default.WaitForGuestsSeconds;
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Expect(class'CoopDropWait'.static.OnItsWay(1) != "", "the guest that loads the map does not hold the first turn");
	ExpectInt("who gives orders to the guest's soldiers before the press", class'CoopRole'.static.ControllerOf(1), 1);

	class'CoopDropWait'.static.StartWithoutAll();
	ExpectStr("why the guest holds the first turn after Start without them", class'CoopDropWait'.static.OnItsWay(1), "");
	ExpectStr("why the guest no longer holds the first turn", class'CoopDropWait'.static.NotOnItsWay(1),
		"the host ended its wait (Start without them, Take over now): the host plays its soldiers");
	class'CoopDropWait'.static.Tick();
	ExpectInt("who gives orders to the guest's soldiers while it loads after the press", class'CoopRole'.static.ControllerOf(1), 0);
	Expect(class'CoopDropWait'.static.HostPlaysFor(1), "the host does not play the guest's soldiers after the press");

	Listener = new class'CoopDropWait';
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	class'CoopDropWait'.static.Tick();
	ExpectInt("who gives orders to the guest's soldiers once it watches the mission", class'CoopRole'.static.ControllerOf(1), 1);
	Expect(!class'CoopDropWait'.static.HostPlaysFor(1), "the host still plays the guest's soldiers once it watches the mission");
}
