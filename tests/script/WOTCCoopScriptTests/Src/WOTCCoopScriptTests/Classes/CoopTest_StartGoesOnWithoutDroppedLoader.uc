// Shared turns (Q124): a guest whose connection closes while it loads the map is away. It no longer holds the first turn
// of the map from the close on, not only once the roll call ends, and CoopLink's wait for the build's guests still runs.
// Its soldiers still wait for it.
// Break: CoopDropWait.OnItsWay counts a connected guest by CoopRole.ConnectedSlots (the slot stays there until the roll
// call ends), or counts a guest that came back and left as one not back since the build (Rejoined).
class CoopTest_StartGoesOnWithoutDroppedLoader extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	HostInMission();
	class'CoopLink'.default.MissionSlots = Ints(1);
	class'CoopLink'.default.WaitUntil = class'CoopLink'.static.Now() + class'CoopLink'.default.WaitForGuestsSeconds;
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));

	class'CoopRole'.static.ConnectionClosed(0, 1);
	ExpectStr("why the guest whose connection closed holds the first turn", class'CoopDropWait'.static.OnItsWay(1), "");
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the guest's soldiers stopped waiting for it when its connection closed");
}
