// Players 1 and 2 play. Player 2's game crashed while it loaded a map: the host keeps its loading flag and its
// connection. Player 1's connection closes. The roll call waits for player 2's load, at most RollCallLoadSeconds from the
// load's start; then player 2 counts as gone, as player 1 does. The test moves the roll call's end and the load's start
// back in place of waiting.
// Break: CoopRole.Tick waits for a loading guest with no limit, so the host lists player 2 as connected; or it waits
// only for the holder of a claimed slot, so the roll call ends while player 2 loads.
class CoopTest_RollCallCrashedLoader extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopJoin Join;
	local CoopRoster Roster;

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
	ExpectInts("guest slots connected while player 2 loads", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));

	class'CoopRoster'.default.LoadingSince[2] -= class'CoopRole'.default.RollCallLoadSeconds;
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInt("guest slots connected", class'CoopRole'.default.ConnectedSlots.Length, 0);
	class'CoopRoster'.default.LoadingFlags.Length = 0;
}
