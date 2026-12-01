// A guest claims slot 1 of a two-player campaign and waits for a roll call. Its connection closes before the roll call
// ends, and player 1's game answers it. The claimant gets no slot: the host lists only player 1, and the campaign keeps
// two players.
// Break: CoopJoin.OnConnectionClosed keeps the hello of the closed connection waiting, so the roll call's end gives it
// slot 2 and counts it.
class CoopTest_ClaimantLeftDuringRollCall extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopJoin Join;

	HostRuleset();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 12);
	Hello(12, 1);

	EngineCloses(1);
	class'CoopRole'.default.RollReplies = Ints(1);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1));
	ExpectInt("players", class'XComGameState_CoopCampaign'.static.Get().PlayerCount, 2);
}
