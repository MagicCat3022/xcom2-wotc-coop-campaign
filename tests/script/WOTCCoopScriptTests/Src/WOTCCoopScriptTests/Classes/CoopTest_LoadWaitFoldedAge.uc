// Players 1 and 2 play, and the host has player 2 flagged as loading a map since 13 h ago, which CoopDropWait.Since
// folds to -11 h. Player 1's connection closes. The roll call does not wait for that load, which is past
// RollCallLoadSeconds: at its time both slots are gone, as player 2 does not answer. The test moves the roll call's
// end back by RollCallSeconds + 1 in place of waiting that long.
// Break: CoopRole.Tick takes a negative age for a load within RollCallLoadSeconds, so the roll call waits for player 2
// (up to 11 h).
class CoopTest_LoadWaitFoldedAge extends CoopScriptTest;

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
	Connect(Join, 12);
	Hello(12, 2);
	Roster.OnRemoteCommand("CoopLoading", IntParam(2));
	class'CoopRoster'.default.LoadingSince[2] -= 46800;

	EngineCloses(0);
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInt("guest slots connected", class'CoopRole'.default.ConnectedSlots.Length, 0);
	class'CoopRoster'.default.LoadingFlags.Length = 0;
}
