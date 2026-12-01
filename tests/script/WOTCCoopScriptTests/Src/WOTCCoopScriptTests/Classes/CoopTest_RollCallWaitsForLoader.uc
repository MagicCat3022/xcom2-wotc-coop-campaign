// Players 1 and 2 play. Player 2's game loads a map when player 1's connection closes, so player 2 answers the roll call
// only after its load, later than RollCallSeconds. The roll call waits for it: when it ends, slot 1 is gone and player 2
// keeps slot 2. The test moves the roll call's end back by RollCallSeconds + 1 in place of waiting that long.
// Break: CoopRole.Tick waits only for the holder of a claimed slot, so the roll call ends while player 2 loads, and
// player 2 counts as gone.
class CoopTest_RollCallWaitsForLoader extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopJoin Join;
	local CoopRoster Roster;
	local array<byte> Here;

	HostRuleset();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	class'CoopRole'.default.RollCallSeconds = 5;
	class'CoopRole'.default.RollCallLoadSeconds = 30;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 3;
	Submit(Frame);
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Roster = new class'CoopRoster';
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 12);
	Hello(12, 2);
	Roster.OnRemoteCommand("CoopLoading", IntParam(2));

	EngineCloses(0);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	// player 2's load is over: its "CoopHere"(token, slot), then "CoopLoaded"
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(2, Here);
	class'CoopRole'.static.OnHere(Here);
	Roster.OnRemoteCommand("CoopLoaded", IntParam(2));
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}
