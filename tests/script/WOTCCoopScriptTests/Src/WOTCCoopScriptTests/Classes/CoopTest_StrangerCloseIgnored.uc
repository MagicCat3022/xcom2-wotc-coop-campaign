// A connection that never logged in closes while the host sends a history to the guest (lategame_soak 2026-11-29:
// the connection of an internet host closed during the host's handoff, the host dropped the transfer, and the guest
// never got its turn). Nothing changes: the transfer runs on, the guest keeps the baton, and no roll call starts.
// Connection 0 is the guest's and has logged in; connection 1 never logged in. The engine calls each close delegate
// with the closing connection still in its list (XCom2.exe +0xdeffa0), and removes it after the last.
// Break: CoopRoster, CoopJoin or CoopSession handles the close as a player's (the pacer drops the transfer, a roll call
// starts, the host takes the baton), or CoopRole.IsStranger takes a connection without a login for a player's.
class CoopTest_StrangerCloseIgnored extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local CoopRoster Roster;
	local CoopJoin Join;
	local CoopSession Session;

	NetMgr = `XCOMNETMANAGER;
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.RollToken = 0;
	class'CoopRoster'.default.LiveConnections = 1;
	class'CoopRoster'.default.JoiningConnections = 0;
	class'CoopSession'.default.bMirrorClient = false;
	class'CoopSession'.default.bHasBaton = false;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.default.MissionAckSlots.Length = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	NetMgr.OutGameData.Length = 0;
	NetMgr.OutGameData.AddItem(Piece(1, 0, ePDS_Sent));
	class'CoopHistoryPacer'.default.Held.Length = 0;
	class'CoopHistoryPacer'.default.Held.AddItem(Piece(2, 0));
	class'CoopHistoryPacer'.default.bRunning = true;
	NetMgr.Connections.Add(2);
	NetMgr.Connections[0].ConnectedPlayerName = "Guest";
	Roster = new class'CoopRoster';
	Join = new class'CoopJoin';
	Session = new class'CoopSession';

	Roster.OnConnectionClosed(1);
	Join.OnConnectionClosed(1);
	Session.OnConnectionClosed(1);
	Expect(class'CoopHistoryPacer'.static.Active(), "the transfer to the guest ended");
	ExpectInts("the engine's queue", OrderIndices(NetMgr.OutGameData), Ints(1));
	ExpectInt("pieces still held", class'CoopHistoryPacer'.default.Held.Length, 1);
	ExpectInt("roll call", class'CoopRole'.default.RollToken, 0);
	Expect(!class'CoopSession'.default.bHasBaton, "the host took the baton from the guest");
	ExpectInt("players connected", class'CoopRoster'.default.LiveConnections, 1);
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopHistoryPacer'.default.Held.Length = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
