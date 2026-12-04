// With the mod check on, a guest whose mods differ joins a mission that runs. Its hello gets it a slot, and the host
// refuses it at its mods answer: nobody waits for that guest. A guest whose mods match, joining after it, gets the launch
// wait for the same slot.
// Break: the launch wait starts when a game takes the slot (CoopDropWait.SlotJoined), before the mods answer: the refused
// guest is awaited, with a status line and a Start without them button, and the host later reports that a player who
// never joined did not load the mission. Or no join starts the wait.
class CoopTest_RefusedJoinNoLaunchWait extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	HostRuleset();
	HostBeforeHellos();
	HostInMission();
	class'CoopJoin'.default.bGateJoinOnMods = true;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 1;
	Submit(Frame);

	Hello(21, 0);
	class'CoopJoin'.static.OnModsResult(false, "+CoopDummyA", 21);
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the host waits for a guest whose join it refused");
	Expect(InStr(class'CoopStatusLine'.static.Text(), "to load the mission") == INDEX_NONE,
		"status line for a guest whose join the host refused: " $ class'CoopStatusLine'.static.Text());

	Hello(22, 0);
	class'CoopJoin'.static.OnModsResult(true, "", 22);
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host does not wait for a guest whose join it accepted");
}
