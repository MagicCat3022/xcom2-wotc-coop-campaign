//---------------------------------------------------------------------------------------
//  FILE:    CoopTestNet.uc
//  PURPOSE: The network of a script test that checks what the mod sends (CoopScriptTest.TestNet): it keeps each
//           remote command instead of sending it, and counts the history sends and merge states instead of sending
//           them. A guest's test sets bClientConnection for a connection to the host. A connection attempt
//           (CreateClient) succeeds, goes nowhere and is counted (ClientsCreated), and Disconnect closes the client
//           connection for every close delegate. A server (CreateServer) opens nowhere and is counted (ServersOpened);
//           it is open until Disconnect, like the engine's.
//---------------------------------------------------------------------------------------
class CoopTestNet extends XComGameStateNetworkManager;

struct SentCommand
{
	var string Command;
	var array<byte> Params;
};

var array<SentCommand> Sent;
var int HistorySends, PartialSends, MergesSent, ServersOpened, ClientsCreated;
var bool bClientConnection, bServerConnection;

// The host's server (CoopLink.HostOpen) opens nowhere
function bool CreateServer(URL InURL, out String Error)
{
	ServersOpened++;
	bServerConnection = true;
	return true;
}

function bool HasServerConnection()
{
	return bServerConnection;
}

// The guest's connection attempt (CoopLink.TryConnect) goes nowhere
function bool CreateClient(URL InURL, out String Error)
{
	ClientsCreated++;
	return true;
}

// The engine closes the client connection inside Disconnect and runs every close delegate before it returns (run
// 20261202-091049-test_cancelled_join_keeps_no_slot, B's log at the Cancel click)
function Disconnect()
{
	local delegate<OnNotifyConnectionClosed> Closed;

	bClientConnection = false;
	bServerConnection = false;
	foreach NotifyConnectionClosedDelegates(Closed)
	{
		Closed(0);
	}
}

function ResetConnectionData()
{
}

function bool HasClientConnection()
{
	return bClientConnection;
}

function bool HasConnections()
{
	return bClientConnection || bServerConnection;
}

function SendHistory(XComGameStateHistory History, X2EventManager EventManager)
{
	HistorySends++;
}

function SendPartialHistory(XComGameStateHistory History, X2EventManager EventManager)
{
	PartialSends++;
}

function SendMergeGameState(XComGameState GameState)
{
	MergesSent++;
}

function SendRemoteCommand(string Command, array<byte> RawParams)
{
	local SentCommand Entry;

	Entry.Command = Command;
	Entry.Params = RawParams;
	Sent.AddItem(Entry);
}

function int Count(string Command)
{
	local SentCommand Entry;
	local int Found;

	foreach Sent(Entry)
	{
		if (Entry.Command == Command)
		{
			Found++;
		}
	}
	return Found;
}

// The parameters of the last command named Command; none when it was not sent
function array<byte> LastParams(string Command)
{
	local array<byte> Params;
	local int i;

	for (i = Sent.Length - 1; i >= 0; i--)
	{
		if (Sent[i].Command == Command)
		{
			return Sent[i].Params;
		}
	}
	return Params;
}

// The int parameters of the last command named Command, for commands that carry only ints
function array<int> LastInts(string Command)
{
	local array<byte> Params;
	local array<int> Values;

	Params = LastParams(Command);
	while (Params.Length > 0)
	{
		Values.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
	}
	return Values;
}

// The last command named Command that carries a slot and a string, as "<slot> <string>"; "" when none was sent
function string LastSlotLine(string Command)
{
	local array<byte> Params;
	local int Slot;

	Params = LastParams(Command);
	if (Params.Length == 0)
	{
		return "";
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	return Slot @ class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
}

// The receiver a "CoopBatonGrant" names (its last parameter), -1 when none was sent
function int GrantReceiver()
{
	local array<byte> Params;

	Params = LastParams("CoopBatonGrant");
	if (Params.Length == 0)
	{
		return -1;
	}
	class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
	class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	return class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
}
