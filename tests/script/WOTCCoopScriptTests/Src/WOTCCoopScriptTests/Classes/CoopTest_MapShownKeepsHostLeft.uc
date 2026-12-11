// A guest loads the mission map, and in the load's last seconds (the base game keeps the map black for 4 s) the host
// says that it loads a save (CoopLeaving, KIND_LOAD) and its connection closes. The guest's screen names the host and
// the load, and the end of the load (the mission map shows) leaves it up: the guest leaves the map with the screen,
// which offers Stop waiting on the main menu until the guest rejoins. A load the host stays through ends the screen
// when the map shows.
// Break: CoopMissionLoading.MissionMapShown ends the screen that waits for the host (run
// 20261211-094119-test_host_load_mission[pausemenu]-sn581gxw: the screen closed 0.5 s after it named the host's load,
// and the guest sat on the main menu with no screen until it rejoined), or keeps the screen of a load the host stayed
// through.
class CoopTest_MapShownKeepsHostLeft extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	LoadsMissionMap(Net);
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_LOAD);
	Net.bClientConnection = false;
	class'CoopLink'.static.GuestLostHost(1);
	class'CoopMissionLoading'.static.MissionMapShown();
	Expect(class'CoopMissionLoading'.default.bActive, "the screen ended as the mission map showed, with the host loading a save");
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "ANN IS LOADING A SAVE");

	LoadsMissionMap(Net);
	class'CoopMissionLoading'.static.MissionMapShown();
	Expect(!class'CoopMissionLoading'.default.bActive, "the screen stayed up as the mission map showed");
}

// The guest's screen of a launch as it loads the mission map: the host's "CoopMissionBuilding", the host took the guest
// back, and its "CoopLoadMission" (CoopTacticalNet). The connection is up.
static function LoadsMissionMap(CoopTestNet Net)
{
	Net.bClientConnection = true;
	class'CoopMissionLoading'.static.Begin("Operation Iron Giant");
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_JOINING, "the host took us back");
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_LOADING, "loading the map");
}
