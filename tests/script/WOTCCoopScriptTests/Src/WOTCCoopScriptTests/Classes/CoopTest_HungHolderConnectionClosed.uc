// Player 1's game hangs, the player starts the game again, and it claims slot 1. The hung game's connection stays in
// the network manager's list until the engine's time-out (180 s), and the host holds every history while it does. Both
// games log in with the same name; with its hello each sent its join nonce as an engine sync point, which the host's
// engine wrote into its connection's entry. A connection that never logged in closes first, so the later entries move
// up. The roll call finds the hung game silent: the host closes the hung game's connection, and the restarted game's
// stays.
// Break: CoopJoin.RollCallEnded closes no connection, or closes the one with the claimant's nonce.
class CoopTest_HungHolderConnectionClosed extends CoopScriptTest;

var array<int> ClosedIdx;

function OnClosed(int ConnectionIdx)
{
	ClosedIdx.AddItem(ConnectionIdx);
}

// The engine accepts a connection; a game with join nonce Nonce logs in on it and sends its nonce as a sync point
// (Nonce 0: nothing comes in on it).
function Connect(CoopJoin Join, int Nonce)
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx;

	NetMgr = `XCOMNETMANAGER;
	Idx = NetMgr.Connections.Length;
	NetMgr.Connections.Add(1);
	Join.OnAcceptedConnection(Idx);
	if (Nonce != 0)
	{
		NetMgr.Connections[Idx].ConnectedPlayerName = "Meowster's Kitten :3";
		NetMgr.ReceiveSyncPoint(Idx, IntParam(Nonce));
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
	Connect(Join, 0);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 12);
	Hello(12, 1);
	EngineCloses(0);
	NetMgr.AddNotifyConnectionClosedDelegate(OnClosed);

	class'CoopRole'.static.RollCallDone();
	ExpectInts("connections the close delegates got", ClosedIdx, Ints(0));
	ExpectInt("connections left", NetMgr.Connections.Length, 1);
	ExpectInt("nonce in the connection left (12 = the restarted game's)", NetMgr.Connections[0].CurrentSyncPoint, 12);
}
