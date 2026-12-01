// Players 1 and 2 play. Player 2's game quits while it loads a map, a load that began OldAge seconds ago: the host keeps
// its loading flag and that start. A new game takes slot 2 and loads a map, and player 1's connection closes during
// that load. The roll call waits for the new game's load, which began now: when the new game answers after its load,
// it keeps slot 2. The test moves the roll call's end back by RollCallSeconds + 1 in place of waiting that long.
// OldAge 60 s is past RollCallLoadSeconds; CoopTest_LoadFlagNotCarriedOverDay takes 13 h, which CoopDropWait.Since
// folds to -11 h.
// Break: CoopRole.SlotConnected keeps the slot's loading flag, so the new game's load keeps the old start, and the roll
// call ends while the new game loads.
class CoopTest_LoadFlagNotCarriedOver extends CoopScriptTest;

var int OldAge;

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
	class'CoopRoster'.default.LoadingSince[2] -= OldAge;
	EngineCloses(1);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Here);
	class'CoopRole'.static.OnHere(Here);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();

	Connect(Join, 13);
	Hello(13, 2);
	Roster.OnRemoteCommand("CoopLoading", IntParam(2));
	EngineCloses(0);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("guest slots connected while the new game loads", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
	// the new game's load is over: its "CoopHere"(token, slot), then "CoopLoaded"
	Here.Length = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(2, Here);
	class'CoopRole'.static.OnHere(Here);
	Roster.OnRemoteCommand("CoopLoaded", IntParam(2));
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}

defaultproperties
{
	OldAge=60
}
