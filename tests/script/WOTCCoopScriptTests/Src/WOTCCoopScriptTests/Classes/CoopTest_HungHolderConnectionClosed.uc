// Player 1's game hangs, the player starts the game again, and it claims slot 1 over direct IP. The hung game's
// connection stays in the network manager's list until the engine's time-out (180 s), and the host holds every
// history while it does. Both games log in with the same name; the join nonce in each login tells their connections
// apart. A connection that never logged in closes first, so the later entries move up. The roll call finds the hung
// game silent: the host closes the hung game's connection, and the restarted game's stays.
// Break: CoopJoin.RollCallEnded closes no connection, CoopJoin.OnPlayerJoined reads no nonce from the login, or
// CoopRole.ConnectionGone leaves the later entries' nonces where they were.
class CoopTest_HungHolderConnectionClosed extends CoopScriptTest;

var array<int> ClosedIdx;

function OnClosed(int ConnectionIdx)
{
	ClosedIdx.AddItem(ConnectionIdx);
}

// The engine accepts a connection; a game logs in on it with RequestURL ("" = no login), and CurrentSyncPoint marks
// the entry for the test.
function Connect(CoopJoin Join, string RequestURL, int Mark)
{
	local XComGameStateNetworkManager NetMgr;
	local UniqueNetId NoId;
	local int Idx;

	NetMgr = `XCOMNETMANAGER;
	Idx = NetMgr.Connections.Length;
	NetMgr.Connections.Add(1);
	NetMgr.Connections[Idx].CurrentSyncPoint = Mark;
	Join.OnAcceptedConnection(Idx);
	if (RequestURL != "")
	{
		NetMgr.Connections[Idx].ConnectedPlayerName = "Meowster's Kitten :3";
		Join.OnPlayerJoined(RequestURL, "127.0.0.1", NoId, false);
	}
}

// The engine closes connection Idx: the connection delegates, then its entry leaves the list.
function EngineCloses(int Idx)
{
	local XComGameStateNetworkManager NetMgr;
	local delegate<XComGameStateNetworkManager.OnNotifyConnectionClosed> Closed;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.NotifyConnectionClosedDelegates.Length; i++)
	{
		Closed = NetMgr.NotifyConnectionClosedDelegates[i];
		Closed(Idx);
	}
	NetMgr.Connections.Remove(Idx, 1);
}

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local CoopJoin Join;

	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	NetMgr = `XCOMNETMANAGER;
	Join = new class'CoopJoin';
	NetMgr.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, "", 1);
	Connect(Join, "?Name=Meowster's Kitten :3?CoopNonce=11", 2);
	Hello(11, 1);
	Connect(Join, "?Name=Meowster's Kitten :3?CoopNonce=12", 3);
	Hello(12, 1);
	EngineCloses(0);
	NetMgr.AddNotifyConnectionClosedDelegate(OnClosed);

	class'CoopRole'.static.RollCallDone();
	ExpectInts("connections the close delegates got", ClosedIdx, Ints(0));
	ExpectInt("connections left", NetMgr.Connections.Length, 1);
	ExpectInt("mark of the connection left (3 = the restarted game's)", NetMgr.Connections[0].CurrentSyncPoint, 3);
}
