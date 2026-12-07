// A guest with its slot has heard nothing from its host for SilenceSeconds + 1: the host's game froze or crashed, or the
// network dropped. The guest leaves the connection (the teardown at its next tick closes it) and reconnects. When the
// connection has closed, its screen says that the connection to the host was lost, names the host and how long it was
// silent, and says that the guest rejoins once the host is back.
// Break: CoopHeartbeat.Watch on a guest leaves a silent host alone, or HostGone's reason does not reach the screen.
class CoopTest_HeartbeatSilentHostLeft extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;

	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	Expect(class'CoopLink'.default.bTearDownPending, "no teardown of the connection to the silent host");
	Expect(class'CoopLink'.default.bReconnecting, "the guest does not reconnect to the silent host");
	// the teardown closes the connection (CoopJoin.OnConnectionClosed) in a co-op campaign
	Frame = NewFrame();
	AddSquadCampaign(Frame);
	Submit(Frame);
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopLeaving'.default.HostKind = 0;
	class'CoopLink'.default.bGuestSteam = false;
	class'CoopLink'.static.GuestLostHost(1);
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "CONNECTION TO THE HOST LOST");
	ExpectText("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "No word from Ann for");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You rejoin once they are back in the campaign.");
}
