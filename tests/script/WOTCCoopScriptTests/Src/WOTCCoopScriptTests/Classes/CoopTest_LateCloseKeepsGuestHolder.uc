// With 3 players, player 1's game is gone while player 2 holds control. The roll call finds player 1 silent and takes it
// off the connected guests; then the host closes player 1's connection: over Steam once its Steam session is closed
// (CoopSteamJoin.HostGuestGone), and when a restarted game of player 1 claims its slot (CoopJoin.RollCallEnded). Player
// 2 stays the only holder: the host does not take control, and keeps its batch for the guests.
// Break: CoopSession.OnConnectionClosed takes a close that leaves one guest connected for the last guest's
// (ConnectedSlots.Length > 1): the host takes control too and drops its batch.
class CoopTest_LateCloseKeepsGuestHolder extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local CoopSession Session;
	local CoopJoin Join;

	Session = new class'CoopSession';
	class'CoopSession'.default.bMirrorClient = false;

	// over Steam: player 1's Steam session closed
	NetMgr = TestNet();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = true;
	class'CoopSteamJoin'.default.GuestSteamIds.Length = 0;
	class'CoopSteamJoin'.default.GuestLoginNames.Length = 0;
	class'CoopSteamJoin'.default.SessionUp.Length = 0;
	class'CoopSteamJoin'.default.GuestLoginNames[1] = "Guest A";
	class'CoopSteamJoin'.default.SessionUp[1] = 0;
	class'CoopSteamJoin'.default.SessionUp[2] = 1;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames[2] = "Guest B";
	NetMgr.Connections.Length = 2;
	NetMgr.Connections[0].ConnectedPlayerName = "Guest B";
	NetMgr.Connections[1].ConnectedPlayerName = "Guest A";
	NetMgr.ReceiveSyncPoint(0, IntParam(21));
	NetMgr.ReceiveSyncPoint(1, IntParam(11));
	class'CoopJoin'.default.HelloNonces = Ints(21, 11);
	class'CoopJoin'.default.HelloSlots = Ints(2, 1);
	NetMgr.AddNotifyConnectionClosedDelegate(Session.OnConnectionClosed);
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 2;
	class'CoopSession'.default.BatchObjects = Ints(41);
	class'CoopRole'.default.RollToken = 1;
	class'CoopRole'.default.RollReplies = Ints(2);
	class'CoopRole'.static.RollCallDone();
	ExpectInt("connections left after player 1's Steam session closed", NetMgr.Connections.Length, 1);
	Expect(!class'CoopSession'.default.bHasBaton, "the host took control when player 1's Steam session closed");
	ExpectInts("the batch for the guests after player 1's Steam session closed", class'CoopSession'.default.BatchObjects,
		Ints(41));

	// a restarted game of player 1 claims slot 1
	NetMgr = TestNet();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	Join = new class'CoopJoin';
	NetMgr.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	NetMgr.AddNotifyConnectionClosedDelegate(Session.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 21);
	Hello(21, 2);
	Connect(Join, 12);
	Hello(12, 1);
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 2;
	class'CoopSession'.default.BatchObjects = Ints(41);
	class'CoopRole'.default.RollReplies = Ints(2);
	class'CoopRole'.static.RollCallDone();
	ExpectInt("connections left after the claim", NetMgr.Connections.Length, 2);
	ExpectInts("guest slots connected after the claim", class'CoopRole'.default.ConnectedSlots, Ints(2, 1));
	Expect(!class'CoopSession'.default.bHasBaton, "the host took control when a restarted game of player 1 claimed its slot");
	ExpectInts("the batch for the guests after the claim", class'CoopSession'.default.BatchObjects, Ints(41));
}
