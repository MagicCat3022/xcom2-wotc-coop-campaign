// A connection that never logs in holds the host's merges for CoopRole.LOGIN_SECONDS host ticks at most, and nothing
// after that: the host's tick takes it off the network manager's list, and the roster counts no join for it, so no
// merge, history or guest slot waits for it (lategame_soak 2026-11-29: the connection of an internet host,
// 3.237.169.166, counted as a joining guest for 40 s).
// The limit counts the seconds the host's game ran (its ticks), not the clock: a guest that connects just before the
// host's game blocks for the movie after the first mission logs in after the movie (run
// 20261130-090513-steamprobe_button). The test runs the ticks with no time passing between them.
// The guest of connection 0 has logged in and loaded the Avenger. The engine accepts connection 1, which sends no
// login.
// Break: the roster counts a join at the accept, CoopRole.DropStrangers keeps the connection, drops it before its
// LOGIN_SECONDS-th tick or measures the clock, or HoldMerges lets merges out to a connection that has not logged in.
class CoopTest_StrangerDropped extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local CoopRoster Roster;
	local CoopJoin Join;
	local int Tick;

	NetMgr = `XCOMNETMANAGER;
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopRole'.default.LoginTicks.Length = 0;
	class'CoopRoster'.default.LiveConnections = 1;
	class'CoopRoster'.default.JoiningConnections = 0;
	class'CoopRoster'.default.HoldSince = 0;
	class'CoopRoster'.default.LoadingFlags.Length = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopHistoryPacer'.default.Held.Length = 0;
	NetMgr.Connections.Add(1);
	NetMgr.Connections[0].ConnectedPlayerName = "Guest";
	Roster = new class'CoopRoster';
	Join = new class'CoopJoin';

	NetMgr.Connections.Add(1);
	Roster.OnAcceptedConnection(1);
	Join.OnAcceptedConnection(1);
	Expect(class'CoopRoster'.static.HoldMerges(), "merges go out to connection 1 before it logs in");

	for (Tick = 1; Tick < class'CoopRole'.const.LOGIN_SECONDS; Tick++)
	{
		class'CoopRole'.static.DropStrangers();
	}
	ExpectInt("connections in the list one tick before the login limit", NetMgr.Connections.Length, 2);

	class'CoopRole'.static.DropStrangers();
	ExpectInt("connections in the network manager's list", NetMgr.Connections.Length, 1);
	Expect(NetMgr.Connections[0].ConnectedPlayerName == "Guest", "the guest's connection left the list");
	Expect(!class'CoopRoster'.static.HoldMerges(), "merges held after the login limit");
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1));
}
