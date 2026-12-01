// Players 1 and 2 load a map, and player 1's own connection closes during the load (its game died): the closed entry
// holds the nonce of player 1's hello. The roll call waits for player 2's load, as player 2 cannot answer before its
// end, but not for player 1's, as player 1 cannot answer at all: once player 2 has answered, the roll call ends at its
// time and slot 1 is gone. The test moves the roll call's end back by RollCallSeconds + 1 in place of waiting that long.
// Break: CoopJoin.OnConnectionClosed finds no slot for the closed entry, so the roll call waits for player 1's load
// until RollCallLoadSeconds.
class CoopTest_ClosedLoaderNotAwaited extends CoopScriptTest;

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
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Roster.OnRemoteCommand("CoopLoading", IntParam(2));

	EngineCloses(0);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("guest slots connected while player 2 loads", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
	// player 2's load is over: its "CoopHere"(token, slot), then "CoopLoaded"
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(2, Here);
	class'CoopRole'.static.OnHere(Here);
	Roster.OnRemoteCommand("CoopLoaded", IntParam(2));
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
	class'CoopRoster'.default.LoadingFlags.Length = 0;
}
