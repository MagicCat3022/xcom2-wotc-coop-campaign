// Player 1's game crashed while it loaded a map: the host keeps its loading flag and its connection. A guest claims
// slot 1. The roll call waits for player 1's load, at most RollCallLoadSeconds from the load's start; then player 1
// counts as silent: the host closes its connection, and the claimant gets slot 1. The test moves the roll call's end
// and the load's start back in place of waiting.
// Break: CoopRole.Tick waits for a loading holder with no limit, so the claimant never gets a slot.
class CoopTest_ClaimOfCrashedLoader extends CoopScriptTest;

var array<int> ClosedIdx;

function OnClosed(int ConnectionIdx)
{
	ClosedIdx.AddItem(ConnectionIdx);
}

function Run()
{
	local CoopJoin Join;
	local CoopRoster Roster;

	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	class'CoopRole'.default.RollCallSeconds = 5;
	class'CoopRole'.default.RollCallLoadSeconds = 30;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Roster = new class'CoopRoster';
	Connect(Join, 11);
	Hello(11, 1);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Connect(Join, 12);
	Hello(12, 1);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();

	class'CoopRoster'.default.LoadingSince[1] -= class'CoopRole'.default.RollCallLoadSeconds;
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(OnClosed);
	class'CoopRole'.static.Tick();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(-1, 1));
	ExpectInts("connections the close delegates got", ClosedIdx, Ints(0));
	class'CoopRoster'.default.LoadingFlags.Length = 0;
}
