//---------------------------------------------------------------------------------------
//  FILE:    CoopTestNet.uc
//  PURPOSE: The network of a script test that checks what the mod sends (CoopScriptTest.TestNet): it keeps each
//           remote command instead of sending it, and counts the history sends and merge states instead of sending
//           them. A guest's test sets bClientConnection for a connection to the host. A connection attempt
//           (CreateClient) succeeds and goes nowhere.
//---------------------------------------------------------------------------------------
class CoopTestNet extends XComGameStateNetworkManager;

struct SentCommand
{
	var string Command;
	var array<byte> Params;
};

var array<SentCommand> Sent;
var int HistorySends, PartialSends, MergesSent;
var bool bClientConnection;

// The guest's connection attempt (CoopLink.TryConnect) goes nowhere
function bool CreateClient(URL InURL, out String Error)
{
	return true;
}

function bool HasClientConnection()
{
	return bClientConnection;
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
