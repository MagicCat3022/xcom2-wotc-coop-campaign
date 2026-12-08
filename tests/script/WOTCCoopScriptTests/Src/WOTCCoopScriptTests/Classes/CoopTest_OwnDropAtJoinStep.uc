// This game counts the host as gone in the join's step 2, after the host took it back for the mission (the host went
// silent: CoopHeartbeat.HostGone). The screen says that the connection was lost and that the host stopped responding,
// and this game keeps reconnecting behind it with no time limit and offers Stop waiting. The screen is back in its first
// step, where a failed attempt's close keeps it up.
// Break: CoopLink.GuestLostHost names the host's close in place of this game's own reason, stops the reconnect behind the
// screen, or keeps the join's screen in step 2.
class CoopTest_OwnDropAtJoinStep extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	Net.bClientConnection = true;
	class'CoopMissionLoading'.static.Begin("Operation Iron Giant");
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_JOINING, "the host took us back");
	class'CoopLink'.static.DropHost(class'CoopMissionLoading'.const.LEFT_SILENT, "Ann stopped responding");
	Net.bClientConnection = false;
	class'CoopLink'.static.GuestLostHost(1);    // the close of CoopLink's teardown
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "CONNECTION LOST");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Ann stopped responding");
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped reconnecting behind the screen");
	ExpectStr("the screen's button", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
	Expect(class'CoopMissionLoading'.static.WaitsForConnection(), "a failed attempt's close would take the screen down");
	class'CoopMissionLoading'.static.End("the test is over");
	class'CoopMissionLoading'.default.bTestClock = false;
}
