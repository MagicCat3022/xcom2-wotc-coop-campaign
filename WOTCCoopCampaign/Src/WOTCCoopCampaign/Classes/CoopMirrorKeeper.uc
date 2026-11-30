//---------------------------------------------------------------------------------------
//  FILE:    CoopMirrorKeeper.uc
//  PURPOSE: Keeps every connection's mirror event manager until the game exits.
//           The network manager gives each connection a mirror X2EventManager
//           (ConnectionInfo.EventManagerMirror). A new X2EventManager copies the native pointer
//           CriticalSection of Default__X2EventManager, whose PostLoad created it; only PostLoad gives an
//           event manager a critical section of its own. X2EventManager.BeginDestroy deletes CriticalSection
//           (XCom2.exe +0xad5d30), so every collected mirror frees that same 48-byte block again. The
//           repeated frees corrupt tbbmalloc's list of free 48-byte blocks, and a later allocation of that size
//           crashes the game (tbbmalloc.dll+0x29c9, in soak40 runs at missions 15 to 30). Co-op opens a
//           connection per guest for each map, so every mission collects mirrors; single player has none.
//           A kept mirror is never collected while the game runs. At exit UObject::StaticExit destroys every
//           object, the class default and each kept mirror among them, so each of them frees the block once
//           more; in 11 lab exits without the heap check the game still closed its log normally. No script
//           reaches the pointer: it is private native state, and only PostLoad sets one of an object's own.
//           In a dump taken as the game collected a mirror, the mirror held no listeners, so each kept mirror
//           costs a few hundred bytes.
//           A plain Object, kept alive by the network manager's delegate arrays.
//---------------------------------------------------------------------------------------
class CoopMirrorKeeper extends Object config(CoopCampaign);

var config bool bInited;    // config only so the default may be written
var array<X2EventManager> Kept;

static function Init()
{
	local CoopMirrorKeeper Keeper;
	local XComGameStateNetworkManager NetMgr;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Keeper = new class'CoopMirrorKeeper';
	NetMgr = `XCOMNETMANAGER;
	NetMgr.AddNotifyAcceptedConnectionDelegate(Keeper.OnAcceptedConnection);
	NetMgr.AddPlayerJoinedDelegate(Keeper.OnPlayerJoined);
	NetMgr.AddNotifyConnectionClosedDelegate(Keeper.OnConnectionClosed);
	NetMgr.AddReceiveRemoteCommandDelegate(Keeper.OnRemoteCommand);
	Keeper.KeepMirrors();
}

// Every event of a connection looks again: the network manager may build a connection's mirrors after it calls the
// accept delegates, and a remote command arrives every few seconds while a guest is connected.
function OnAcceptedConnection(int ConnectionIdx)
{
	KeepMirrors();
}

function OnPlayerJoined(string RequestURL, string Address, const UniqueNetId UniqueId, bool bSupportsAuth)
{
	KeepMirrors();
}

function OnConnectionClosed(int ConnectionIdx)
{
	KeepMirrors();
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	KeepMirrors();
}

function KeepMirrors()
{
	local XComGameStateNetworkManager NetMgr;
	local X2EventManager Mirror;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.Connections.Length; i++)
	{
		Mirror = NetMgr.Connections[i].EventManagerMirror;
		if (Mirror != none && Kept.Find(Mirror) == INDEX_NONE)
		{
			Kept.AddItem(Mirror);
			`log("kept" @ Mirror.Name @ "of connection" @ i $ ", kept" @ Kept.Length,, 'CoopLink');
		}
	}
}
