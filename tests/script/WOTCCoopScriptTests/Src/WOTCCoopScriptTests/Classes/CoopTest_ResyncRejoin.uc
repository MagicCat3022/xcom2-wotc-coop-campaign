// A guest whose resyncs gave up chooses Rejoin in the give-up's dialog. Its game leaves the connection and keeps
// reconnecting behind a loading screen that says it rejoins Ann's campaign and why, where the reconnect's join loads
// Ann's campaign.
// Break: CoopResync.RejoinAnswer leaves the connection open, or drops it as the host's close ("ANN LEFT").
class CoopTest_ResyncRejoin extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	Net.bClientConnection = true;
	class'CoopResync'.static.RejoinAnswer(true);
	Expect(class'CoopLink'.default.bTearDownPending, "the guest kept its connection to Ann");
	Net.bClientConnection = false;
	class'CoopLink'.static.GuestLostHost(1);    // the close of CoopLink's teardown
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "REJOINING ANN'S CAMPAIGN");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Your campaign differed from Ann's");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You load Ann's campaign.");
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped reconnecting behind the screen");
	class'CoopMissionLoading'.static.End("the test is over");
	class'CoopMissionLoading'.default.bTestClock = false;
	class'CoopLink'.default.bTearDownPending = false;
	class'CoopLink'.default.bReconnecting = false;
}
