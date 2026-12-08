// Shared turns: the first turn of a map waits for a guest that is not back since the map's build only while CoopLink
// waits for the build's guests (WaitForGuestsSeconds, the bound it has without the hold). Then the guest is away: the
// turn begins and its soldiers wait for it, with no time limit. The guest never came back, so nobody is connected when
// CoopLink's wait ends.
// Break: CoopDropWait.OnItsWay holds a guest that is not back with no end (the first turn waits for good for a game that
// died during the build), or the end of CoopLink's wait (CoopLink.GuestWaitTick) or CoopDropWait.Tick ends the guest's
// launch wait or gives its soldiers to the host.
class CoopTest_StartHoldEndsWithGuestWait extends CoopScriptTest;

function Run()
{
	HostInMission();
	class'CoopLink'.default.bMissionHistorySent = false;
	class'CoopLink'.default.MissionSlots = Ints(1);
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	class'CoopLink'.default.WaitUntil = class'CoopLink'.static.Now() - 1;

	ExpectStr("why the guest not back after CoopLink's wait holds the first turn", class'CoopDropWait'.static.OnItsWay(1), "");
	class'CoopLink'.static.GuestWaitTick();
	Expect(class'CoopLink'.default.bMissionHistorySent, "CoopLink's wait for the build's guests did not end");
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the guest's soldiers stopped waiting for it when CoopLink's wait ended");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	class'CoopLink'.default.bMissionHistorySent = false;
}
