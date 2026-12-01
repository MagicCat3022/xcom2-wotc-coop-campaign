// Player 1's game loads a map when a guest claims slot 1, so it answers the roll call only after its load, later than
// RollCallSeconds. The roll call waits for it: player 1 keeps slot 1, and the claimant gets slot 2 and counts. The test
// moves the roll call's end back by RollCallSeconds + 1 in place of waiting that long.
// Break: CoopRole.Tick ends the roll call at its time while the holder loads, so the claimant gets slot 1.
class CoopTest_ClaimOfLoadingHolder extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopRoster Roster;
	local array<byte> Here;

	HostRuleset();
	HostBeforeHellos();
	class'CoopRole'.default.RollCallSeconds = 5;
	class'CoopRole'.default.RollCallLoadSeconds = 30;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	Roster = new class'CoopRoster';
	Hello(11, 1);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));

	Hello(12, 1);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	// player 1's load is over: its "CoopHere"(token, slot), then "CoopLoaded"
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Here);
	class'CoopRole'.static.OnHere(Here);
	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(1, 2));
	ExpectInt("players", class'XComGameState_CoopCampaign'.static.Get().PlayerCount, 3);
}
