//---------------------------------------------------------------------------------------
//  FILE:    CoopNative.uc
//  PURPOSE: The script side of the mod's native DLL, WOTCCoopNative.asi (tools\native; Ultimate ASI Loader loads it
//           from Binaries\Win64\scripts). Script asks and the DLL answers; the DLL never runs script.
//           WorldInfo.ConsoleCommand("coopnative <command>", false) returns the DLL's answer: the DLL sits in front of
//           the engine's Exec (UXComEngine's FExec slot), and Actor.ConsoleCommand returns what Exec wrote when
//           bWriteToLog is false. Without the DLL the engine does not know the command and the answer is "".
//           Commands: "status" ("coopnative 1 version=<x.y.z> exe=<pin row|unknown> safe=<0|1> features=<list>"),
//           "events" (the DLL's events since the last ask, one per line after "coopnative events n=<count>"), "menu"
//           and "play" (this game is on the main menu or on another map: the DLL's start marker reads clean or
//           running, and two unclean exits in a row start the DLL in safe mode), and "netstat" (the counts of the
//           link to the partners, with "netstat" in the features: "coopnative netstat on=<parts> n=<channels>
//           waiting=<channels holding data back> readfail=<packets this game could not read>", then one line per
//           channel with its sends, resends, NAKs, read failures and deaf time).
//           At each map load (UIScreenListener_CoopNative, at the map's first screen) this game asks for the status,
//           logs it ("CoopNative: status ..."), tells the DLL menu or play, and logs the DLL's events. A guest sends the
//           status with its hello, and the host logs it (CoopJoin.HostOnHello, NoteGuest).
//           Co-op needs the DLL: Problem() names what is wrong when the DLL does not answer, does not know this
//           XCom2.exe or runs in safe mode, and CoopRequirements refuses to host or join with that text.
//           The link's counts go to the log ("CoopNative: netstat, <why>: ...") from the heartbeat's tick
//           (TickNetStat): while a partner is late or this guest's beats go unheard, and while data waits on the link,
//           at most every NET_LOG_SECONDS, and at once when a packet failed its read. A leave because a partner went
//           quiet logs them too (LogNetStat).
//---------------------------------------------------------------------------------------
class CoopNative extends Object config(CoopHarness);

const NET_LOG_SECONDS = 5;    // a stall or data that waits logs the link's counts at most this often

struct NativeStatus
{
	var bool bLoaded;       // the DLL answered "coopnative 1 ..."
	var string Version;     // the DLL's version
	var string Exe;         // the pin row of this XCom2.exe (tools\native_pins.json), "unknown" for an exe it does not know
	var bool bSafe;         // the DLL started in safe mode: it patches nothing but the bridge
	var string Features;    // the DLL's parts that run, comma-separated
};

var config string StatusLine;          // the DLL's last answer to "status" ("" for none)
var config int AskedAt;                // CoopLink.MapLoads + 1 at the last map's ask; 0 before the first
var config array<string> GuestNatives; // host: "<player name>: <their status>" from each guest's hello
var config int NetLoggedAt;            // clock seconds (CoopDropWait.Clock) of the last netstat in the log; 0 = none yet
var config int NetReadFails;           // the read failures in the last netstat answer read
var config string LastNetLog;          // the reason of the last netstat in the log

var config bool bTestAnswers;          // test hook: Ask answers from TestStatus, TestEvents and TestNetStat, not from the console
var config string TestStatus;
var config string TestEvents;
var config string TestNetStat;
var config array<string> TestAsked;    // test hook: the commands Ask got under bTestAnswers

// The DLL's answer to one command ("" without the DLL)
static function string Ask(string Command)
{
	local WorldInfo WI;

	if (default.bTestAnswers)
	{
		default.TestAsked.AddItem(Command);
		if (Command == "status")
		{
			return default.TestStatus;
		}
		if (Command == "netstat")
		{
			return default.TestNetStat;
		}
		return Command == "events" ? default.TestEvents : "coopnative ok";
	}
	WI = class'WorldInfo'.static.GetWorldInfo();
	return WI == none ? "" : WI.ConsoleCommand("coopnative" @ Command, false);
}

// A status line read into its fields; bLoaded is false for any other text
static function NativeStatus Parse(string Line)
{
	local NativeStatus Status;
	local array<string> Words;
	local string Word, Key, Value;
	local int Eq;

	ParseStringIntoArray(Line, Words, " ", true);
	if (Words.Length < 2 || Words[0] != "coopnative" || Words[1] != "1")
	{
		return Status;
	}
	Status.bLoaded = true;
	foreach Words(Word)
	{
		Eq = InStr(Word, "=");
		if (Eq <= 0)
		{
			continue;
		}
		Key = Left(Word, Eq);
		Value = Mid(Word, Eq + 1);
		switch (Key)
		{
			case "version": Status.Version = Value; break;
			case "exe": Status.Exe = Value; break;
			case "safe": Status.bSafe = Value == "1"; break;
			case "features": Status.Features = Value; break;
		}
	}
	return Status;
}

// The map's first screen (UIScreenListener_CoopNative): the status and the DLL's events, once per map load
static function AtMap()
{
	local WorldInfo WI;
	local array<string> Lines;
	local int i;

	if (default.AskedAt == class'CoopLink'.default.MapLoads + 1)
	{
		return;
	}
	default.AskedAt = class'CoopLink'.default.MapLoads + 1;
	default.StatusLine = Ask("status");
	`log("status" @ (default.StatusLine != "" ? default.StatusLine : "none: the native DLL did not answer"),, 'CoopNative');
	if (!Parse(default.StatusLine).bLoaded)
	{
		return;
	}
	WI = class'WorldInfo'.static.GetWorldInfo();
	Ask((WI != none && XComShell(WI.Game) != none) ? "menu" : "play");
	ParseStringIntoArray(Ask("events"), Lines, Chr(10), true);
	for (i = 1; i < Lines.Length; i++)
	{
		`log("native event:" @ Lines[i],, 'CoopNative');
		class'CoopGuestLogLink'.static.NativeEvent(Lines[i]);
	}
}

// The DLL's status. Without an answer at the map's ask it asks again: the lab loads the DLL into a game that runs.
static function NativeStatus Current()
{
	local NativeStatus Status;

	Status = Parse(default.StatusLine);
	if (!Status.bLoaded)
	{
		default.StatusLine = Ask("status");
		Status = Parse(default.StatusLine);
		if (Status.bLoaded)
		{
			`log("status" @ default.StatusLine @ "(after no answer at the map's ask)",, 'CoopNative');
		}
	}
	return Status;
}

// What keeps co-op from running on this machine's native DLL, as the player reads it; "" when nothing does
static function string Problem()
{
	local NativeStatus Status;

	Status = Current();
	if (!Status.bLoaded)
	{
		return "Co-op needs the mod's native part, WOTCCoopNative.asi, and it is not running. Run install.ps1 again "
			$ "to reinstall the mod, then restart the game. If co-op still stays off, the file WOTCCoopNative.log in "
			$ "Documents\\My Games\\XCOM2 War of the Chosen\\XComGame\\Logs\\WOTCCoopNative names the cause.";
	}
	if (Status.Exe == "unknown")
	{
		return "Co-op runs only on the XCOM 2 version it was made for, and this XCom2.exe is another version. Update "
			$ "the game in Steam, then install the newest release of the mod with install.ps1.";
	}
	if (Status.bSafe)
	{
		return "The game crashed twice in a row, so the mod's native part started in safe mode, and co-op stays off "
			$ "until the next start. Restart the game. If it crashes again, send the files in Documents\\My Games\\"
			$ "XCOM2 War of the Chosen\\XComGame\\Logs\\WOTCCoopNative to the mod's authors.";
	}
	return "";
}

// A guest's hello: this game's status for the host's log
static function string HelloText()
{
	local NativeStatus Status;

	Status = Current();
	if (!Status.bLoaded)
	{
		return "none";
	}
	return "version=" $ Status.Version @ "exe=" $ Status.Exe @ "safe=" $ (Status.bSafe ? "1" : "0")
		@ "features=" $ Status.Features;
}

// Host: a guest's hello named its native status ("" from a guest that sent none)
static function NoteGuest(string PlayerName, string Text)
{
	local string Line;
	local int i;

	Line = PlayerName $ ":" @ (Text != "" ? Text : "none");
	`log("player" @ Line,, 'CoopNative');
	for (i = 0; i < default.GuestNatives.Length; i++)
	{
		if (Left(default.GuestNatives[i], Len(PlayerName) + 1) == (PlayerName $ ":"))
		{
			default.GuestNatives[i] = Line;
			return;
		}
	}
	default.GuestNatives.AddItem(Line);
}

// The DLL counts the link: its features name "netstat" (WOTCCoopNative.ini NetStat=1)
static function bool CountsLink()
{
	return InStr("," $ Parse(default.StatusLine).Features $ ",", ",netstat,") != INDEX_NONE;
}

// A number of the netstat answer's first line ("coopnative netstat on=... n=1 waiting=0 readfail=0"); -1 when absent
static function int NetValue(string Head, string Key)
{
	local array<string> Words;
	local string Word;

	ParseStringIntoArray(Head, Words, " ", true);
	foreach Words(Word)
	{
		if (Left(Word, Len(Key) + 1) == (Key $ "="))
		{
			return int(Mid(Word, Len(Key) + 1));
		}
	}
	return -1;
}

// The DLL's netstat answer, "" without one (no DLL, an older DLL, or NetStat=0)
static function string NetStat()
{
	local string Answer;

	if (!CountsLink())
	{
		return "";
	}
	Answer = Ask("netstat");
	return Left(Answer, Len("coopnative netstat ")) == "coopnative netstat " ? Answer : "";
}

// CoopHeartbeat.Tick, every second while this game has partners. Stall is what the heartbeat sees hold the link back
// ("" for nothing): a late partner, or a beat of this guest the host has not heard. The link's counts go to the log
// for a stall or for data that waits on the link, at most every NET_LOG_SECONDS, and at once for a packet that failed
// its read since the last ask.
static function TickNetStat(string Stall)
{
	local string Answer, Head, Why;
	local int ReadFails, Waiting, Lead;

	Answer = NetStat();
	if (Answer == "")
	{
		return;
	}
	Lead = InStr(Answer, Chr(10));
	Head = Lead == INDEX_NONE ? Answer : Left(Answer, Lead);
	ReadFails = NetValue(Head, "readfail");
	Waiting = NetValue(Head, "waiting");
	if (ReadFails > default.NetReadFails)
	{
		Why = "packets from a partner that failed their read since the last ask:" @ (ReadFails - default.NetReadFails);
	}
	else if (class'CoopDropWait'.static.Since(default.NetLoggedAt) >= NET_LOG_SECONDS)
	{
		if (Stall != "")
		{
			Why = Stall;
		}
		else if (Waiting > 0)
		{
			Why = "channels that hold data back:" @ Waiting;
		}
	}
	default.NetReadFails = Max(ReadFails, default.NetReadFails);
	if (Why != "")
	{
		WriteNetStat(Answer, Why);
	}
}

// The link's counts to the log now, with the reason: a leave because a partner went quiet
static function LogNetStat(string Why)
{
	local string Answer;

	Answer = NetStat();
	if (Answer != "")
	{
		WriteNetStat(Answer, Why);
	}
}

static function WriteNetStat(string Answer, string Why)
{
	local array<string> Lines;
	local int i;

	ParseStringIntoArray(Answer, Lines, Chr(10), true);
	`log("netstat," @ Why $ ":" @ Lines[0],, 'CoopNative');
	for (i = 1; i < Lines.Length; i++)
	{
		`log("netstat, channel of the link:" @ Lines[i],, 'CoopNative');
	}
	default.NetLoggedAt = class'CoopDropWait'.static.Clock();
	default.LastNetLog = Why;
}
