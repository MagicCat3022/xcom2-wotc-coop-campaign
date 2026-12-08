// Shared turns (Q116): the first turn of a map waits for a guest on its way to the map (CoopDropWait.OnItsWay, which
// CoopTacticalRuleset.TurnPhase_CoopStartHold reads every frame): first while it is not back since the map's build and
// CoopLink still waits for the build's guests, then while it is connected and loads the map, until it watches the
// mission (its map loaded and its ruleset watching).
// Break: OnItsWay lets a guest that is not back yet, or one that loads, start the turn, or holds a guest that watches.
class CoopTest_StartHoldsForGuestOnItsWay extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;
	local CoopRoster Roster;

	HostInMission();
	class'CoopLink'.default.MissionSlots = Ints(1);
	class'CoopLink'.default.WaitUntil = class'CoopLink'.static.Now() + class'CoopLink'.default.WaitForGuestsSeconds;
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	Expect(class'CoopDropWait'.static.OnItsWay(1) != "", "the guest not back since the build does not hold the first turn");

	class'CoopRole'.static.SlotConnected(1, 0);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Expect(class'CoopDropWait'.static.OnItsWay(1) != "", "the guest that loads the map does not hold the first turn");

	Listener = new class'CoopDropWait';
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	Expect(class'CoopDropWait'.static.OnItsWay(1) != "", "the guest whose map is not loaded yet does not hold the first turn");

	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	ExpectStr("why the guest that watches the mission holds the first turn", class'CoopDropWait'.static.OnItsWay(1), "");
}
