// A transfer to the mission's next map and a Restart Mission keep a dropped guest's drop wait: the new map's XCom group
// splits for that guest though no guest is connected, so its soldiers make a group of their own; on the new map they
// still wait for it, the host does not play them, and the host's status line counts the guest's time away from the drop.
// The test moves the wall clock on in place of waiting.
// Break: CoopLink.HostCloseForMission's reset drops the wait (the host played the dropped guest's soldiers on the next map
// at once, v0.2.8), HostLoadedGame's reset on the restart drops the wait the build carried over, HostMissionReady does
// not resume it, or CoopTactical.MissionHasGuests counts only connected guests (the host's own turn waited for the away
// guest after a restart: run 20261207-043447-test_dropwait_restart).
class CoopTest_MapChangeKeepsDropWait extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 36000;
	DropGuestInMission(1);
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	class'CoopSteamJoin'.default.bStarting = false;
	class'CoopLink'.default.bAutoHostOnLoad = true;
	class'CoopLink'.default.bCloseForMissionBuild = true;
	class'CoopLink'.default.bReopenPending = false;
	class'CoopLink'.default.bReturnPending = false;
	class'CoopLink'.default.LoadCloseAt = 0;
	class'CoopLink'.default.HostPort = 7777;
	Net.bServerConnection = true;    // the host's server stays open while the guest is away

	class'CoopMissionLoading'.default.TestClock += 120;
	class'CoopLink'.static.HostCloseForMission("Operation Test");    // ModifyTacticalTransferStartState
	Expect(class'CoopTactical'.static.MissionHasGuests(), "the next map's XCom group does not split for the away guest");
	class'CoopLink'.static.HostMissionStart(false);
	Expect(class'CoopDropWait'.static.InDropWait(1), "the drop wait ended at the transfer to the next map");
	ExpectInt("who gives orders to the away guest's soldiers on the next map", class'CoopRole'.static.ControllerOf(1), 1);
	ExpectText("status line on the next map", class'CoopStatusLine'.static.Text(),
		"Player 2 dropped 2:00 ago. Their soldiers wait for them.");

	class'CoopMissionLoading'.default.TestClock += 60;
	class'CoopLink'.static.HostCloseForMission("Operation Test");    // HostCloseForRestart
	Expect(class'CoopTactical'.static.MissionHasGuests(), "the restarted mission's XCom group does not split for the away guest");
	class'CoopLink'.static.HostMissionStart(true);
	Expect(class'CoopDropWait'.static.InDropWait(1), "the drop wait ended at the restart");
	ExpectInt("who gives orders to the away guest's soldiers after the restart", class'CoopRole'.static.ControllerOf(1), 1);
	ExpectText("status line after the restart", class'CoopStatusLine'.static.Text(),
		"Player 2 dropped 3:00 ago. Their soldiers wait for them.");
	class'CoopMissionLoading'.default.bTestClock = false;
}
