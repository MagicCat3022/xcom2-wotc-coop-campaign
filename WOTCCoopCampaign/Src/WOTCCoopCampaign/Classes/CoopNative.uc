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
//           running, and two unclean exits in a row start the DLL in safe mode).
//           At each map load (UIScreenListener_CoopNative, at the map's first screen) this game asks for the status,
//           logs it ("CoopNative: status ..."), tells the DLL menu or play, and logs the DLL's events. A guest sends the
//           status with its hello, and the host logs it (CoopJoin.HostOnHello, NoteGuest).
//           Co-op needs the DLL: Problem() names what is wrong when the DLL does not answer, does not know this
//           XCom2.exe or runs in safe mode, and CoopRequirements refuses to host or join with that text.
//---------------------------------------------------------------------------------------
class CoopNative extends Object config(CoopHarness);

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

var config bool bTestAnswers;          // test hook: Ask answers from TestStatus and TestEvents, not from the console
var config string TestStatus;
var config string TestEvents;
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
