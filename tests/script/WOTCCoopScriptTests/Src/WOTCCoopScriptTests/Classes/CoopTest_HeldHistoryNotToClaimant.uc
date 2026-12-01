// With the mod check on, player 1 plays, and a guest whose mods match claims slot 1 and waits for a roll call. Player
// 1's connection closes during the wait, and the host lists slot 1 until the roll call ends. A history the host holds
// until every connection is an approved guest stays held while the claimant has no slot, and goes out once it has one.
// Break: CoopJoin.AllConnectionsApproved counts the claimant's connection in place of the closed one.
class CoopTest_HeldHistoryNotToClaimant extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopJoin Join;

	HostRuleset();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	class'CoopJoin'.default.bGateJoinOnMods = true;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	class'CoopJoin'.static.OnModsResult(true, "", 11);
	Connect(Join, 12);
	Hello(12, 1);
	class'CoopJoin'.static.OnModsResult(true, "", 12);

	EngineCloses(0);
	Expect(!class'CoopJoin'.static.AllConnectionsApproved(), "a held history goes out while the claimant has no slot");

	class'CoopRole'.static.RollCallDone();
	Expect(class'CoopJoin'.static.AllConnectionsApproved(), "a held history stays held after the claimant got slot 1");
	class'CoopJoin'.default.bGateJoinOnMods = false;
}
