// Restart Mission rebuilds the mission with the server closed for the build and player 1 in it. The rebuilt mission's
// first unit actions come through LoadTacticalGame (bLoadingSavedGame), as after a load inside a mission: the host
// reopens one server and waits for player 1, so it does not play player 1's soldiers before player 1 is back.
// Break: CoopLink.HostMissionStart runs HostMissionReady before HostLoadedGame (the v0.2.8 candidate: the load's
// CoopDropWait.Reset dropped the wait the reopen had just started), or HostLoadedGame hosts again over the pending
// reopen.
class CoopTest_RestartKeepsLaunchWait extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	Net = TestNet();
	HostInMission();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSteamJoin'.default.bStarting = false;
	class'CoopLink'.default.bAutoHostOnLoad = true;
	class'CoopLink'.default.bReturnPending = false;
	// CoopLink.HostCloseForRestart closed the server with player 1 in the mission
	class'CoopLink'.default.bMissionRunning = false;
	class'CoopLink'.default.bReopenPending = true;
	class'CoopLink'.default.MissionSlots = Ints(1);
	class'CoopLink'.default.HostPort = 7777;

	class'CoopLink'.static.HostMissionStart(true);
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host does not wait for player 1 after the restart");
	ExpectInt("servers opened", Net.ServersOpened, 1);
}
