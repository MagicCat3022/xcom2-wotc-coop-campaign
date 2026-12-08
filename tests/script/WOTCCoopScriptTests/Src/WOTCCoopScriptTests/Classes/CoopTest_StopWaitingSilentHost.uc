// A guest on the loading screen of a return to the Avenger, connected to its host and 10 s into the wait. The host's
// beats stopped 6 s ago with nothing announced: the screen offers Stop waiting now, not at STOP_SECONDS (120 s)
// (CoopMissionLoading.StopLabel, CoopHeartbeat.Late). A host that is only slow keeps the 120 s: one heard 5 s ago, or
// one in an announced history send, gets no button. A slow PC loads a WOTC mission in well over 45 s.
// Break: StopLabel ignores a late host, or offers the button for a host heard 5 s ago or one that announced a send.
class CoopTest_StopWaitingSilentHost extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.TripFailure = "";
	class'CoopMissionLoading'.default.bReturn = true;
	class'CoopMissionLoading'.default.StartedAt = class'CoopMissionLoading'.static.ClockSeconds() - 10;
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	class'CoopHeartbeat'.default.TickAt = class'CoopDropWait'.static.Clock();
	AgeBeat(0, 5);
	ExpectStr("the host heard 5 s ago", class'CoopMissionLoading'.static.StopLabel(), "");
	AgeBeat(0, 1);
	ExpectStr("the host heard 6 s ago", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
	Beat(0, class'CoopHeartbeat'.const.PHASE_SENDING);
	AgeBeat(0, 10);
	ExpectStr("the host announced a history send 10 s ago", class'CoopMissionLoading'.static.StopLabel(), "");
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bReturn = false;
	HeartbeatIdle();
}
