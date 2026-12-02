//---------------------------------------------------------------------------------------
//  FILE:    CoopHarnessNet.uc
//  PURPOSE: Network event logger for the test harness. A plain Object (not an Actor)
//           because XComGameStateNetworkManager outlives every map: delegates bound to an
//           Actor keep its World alive and the engine asserts on the next map load.
//---------------------------------------------------------------------------------------
class CoopHarnessNet extends Object config(CoopHarness);

var config bool bInited;       // the instance is kept alive by the network manager's delegate arrays
var config bool bPeerJoined;   // set by the PlayerJoined event; config only so the default may be written
var config int JoinCount;      // PlayerJoined events so far (a rejoin is the second)
var config int ClosedCount;    // ConnectionClosed events so far
var config int LoadedCount;    // host: "CoopLoaded" commands so far (a guest finished loading a map)
var config string PartnerFp;  // fingerprint from the partner's last @sendfp, until a @waitfp matches it
var config int SignalCount;   // "CoopTestSignal" commands not yet taken by a @waitsignal
var config int MarkCount;     // "CoopHistoryMark" commands so far (one per history batch the host released)
var config string BlockMovie;  // @blockonaccept: the movie the next accepted connection's next frame blocks the game for

static function Init()
{
	local CoopHarnessNet Net;
	local XComGameStateNetworkManager NetMgr;

	if (default.bInited)
	{
		return;
	}
	Net = new class'CoopHarnessNet';
	default.bInited = true;
	NetMgr = `XCOMNETMANAGER;
	NetMgr.AddPlayerJoinedDelegate(Net.OnPlayerJoined);
	NetMgr.AddNotifyAcceptedConnectionDelegate(Net.OnAcceptedConnection);
	NetMgr.AddNotifyConnectionClosedDelegate(Net.OnConnectionClosed);
	NetMgr.AddReceiveRemoteCommandDelegate(Net.OnRemoteCommand);
	NetMgr.AddReceiveHistoryDelegate(Net.OnReceiveHistory);
}

static function SendCommand(string Command)
{
	local array<byte> Params;

	Params.Length = 0;
	`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
}

static function SendFingerprint()
{
	local array<byte> Params;
	local string Fp;

	Fp = class'CoopSession'.static.Fingerprint();
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Fp, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTestFp", Params);
	`log("sent fp=" $ Fp,, 'CoopHarness');
}

function OnPlayerJoined(string RequestURL, string Address, const UniqueNetId UniqueId, bool bSupportsAuth)
{
	default.JoinCount++;
	`log("event PlayerJoined addr=" $ Address @ "joins=" $ default.JoinCount @ "connections:" @ ConnectionNames(),, 'CoopHarness');
	default.bPeerJoined = true;
}

function OnAcceptedConnection(int ConnectionIdx)
{
	local CoopHarness Harness;

	`log("event AcceptedConnection idx=" $ ConnectionIdx @ "connections:" @ ConnectionNames(),, 'CoopHarness');
	if (default.BlockMovie != "")
	{
		foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopHarness', Harness)
		{
			Harness.SetTimer(0.01f, false, 'BlockForMovie');
		}
	}
}

// Each engine connection with the player name its login gave it (none: it has not logged in), and its sync point when
// it has one (a guest's join nonce, CoopJoin)
static function string ConnectionNames()
{
	local XComGameStateNetworkManager NetMgr;
	local string Out;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.Connections.Length; i++)
	{
		Out $= (i > 0 ? " " : "") $ i $ "='" $ NetMgr.Connections[i].ConnectedPlayerName $ "'"
			$ (NetMgr.Connections[i].CurrentSyncPoint != 0 ? " sync=" $ NetMgr.Connections[i].CurrentSyncPoint : "");
	}
	return Out;
}

function OnConnectionClosed(int ConnectionIdx)
{
	default.ClosedCount++;
	`log("event ConnectionClosed idx=" $ ConnectionIdx @ "closed=" $ default.ClosedCount @ "connections:" @ ConnectionNames(),, 'CoopHarness');
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	`log("event RemoteCommand cmd=" $ Command @ "bytes=" $ RawParams.Length,, 'CoopHarness');
	if (Command == "CoopLoaded")
	{
		default.LoadedCount++;
		`log("guest map loads=" $ default.LoadedCount,, 'CoopHarness');
	}
	if (Command == "CoopHistoryMark")
	{
		default.MarkCount++;
	}
	if (Command == "CoopTestFp")
	{
		default.PartnerFp = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		`log("partner fp=" $ default.PartnerFp,, 'CoopHarness');
	}
	if (Command == "CoopTestSignal")
	{
		default.SignalCount++;
		`log("partner signal",, 'CoopHarness');
	}
	if (Command == "CoopPing")
	{
		SendCommand("CoopPong");
	}
}

function OnReceiveHistory(XComGameStateHistory InHistory, X2EventManager EventManager)
{
	`log("event ReceiveHistory frames=" $ InHistory.GetNumGameStates(),, 'CoopHarness');
}
