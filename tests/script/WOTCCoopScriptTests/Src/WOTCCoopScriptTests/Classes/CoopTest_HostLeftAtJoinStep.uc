// The host's game closes while its guest rejoins it for a mission: the host took the guest back (STEP_JOINING) and the
// guest acknowledged the mission's history, and the host's "load the map" has not come. The guest's screen says that
// the host left, naming it, and the guest stays off the mission: nothing for CoopMissionLoading.CheckLoadOverdue to load
// 20 s later. The close while the host builds the mission (STEP_BUILDING) keeps the launch's screen.
// Break: CoopLink.GuestLostHost reads a close at STEP_JOINING as the mission build's (run
// 20261207-025415-test_mission_load_cut[quit]: no "host left" screen, and the guest loaded the mission alone).
class CoopTest_HostLeftAtJoinStep extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	Net.bClientConnection = true;
	class'CoopMissionLoading'.static.Begin("Operation Iron Giant");
	Net.bClientConnection = false;
	class'CoopLink'.static.GuestLostHost(1);
	Expect(!class'CoopMissionLoading'.default.bHostLeft, "the close for the mission's build shows the host-left screen");
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_JOINING, "the host took us back");
	class'CoopMissionLoading'.default.AckedAt = class'CoopMissionLoading'.static.ClockSeconds();
	class'CoopLink'.static.GuestLostHost(1);
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "THE HOST LEFT");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(),
		"Ann's game closed the connection: it quit or crashed");
	ExpectInt("the clock of the acknowledged mission CheckLoadOverdue loads", class'CoopMissionLoading'.default.AckedAt, 0);
	class'CoopMissionLoading'.static.End("the test is over");
}
