//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestLog.uc
//  PURPOSE: A copy of the mod's log lines, so a guest's game can send them to the host (CoopGuestLogLink).
//
//           Every `log of the mod comes here: the package's Globals.uci makes the macro call Line, which writes the
//           line to the game's log as before (LogInternal) and keeps a copy, "hh:mm:ss.mmm Tag: text". The shipped
//           game lets script read no file (FileWriter does not open; WebResponse.FileExists and LoadParsedUHTM
//           find nothing), so the engine's own lines, a crash's call stack among them, are not in the copy.
//
//           The copy is one stream of text: each line ends in a line feed, and an offset counts the characters from
//           the first line this process kept. The last MAX_LINES lines stay in memory. Once this process is a
//           co-op guest (Activate), the last PERSIST_SEGS * SEG_LINES lines are on disk too: BasicSaveObject writes
//           the segments that changed, at most once per SAVE_MS, when a line comes and on CoopLink's tick (a save
//           took 4.4 ms in run 20261206-235620, most of it the file's open and close). A game that
//           ends before the host has its lines (a crash, a quit) sends them at its next join to the same host: the
//           previous session. A host or a single player saves nothing.
//---------------------------------------------------------------------------------------
class CoopGuestLog extends Object config(CoopCampaign);

const MAX_LINES = 20000;      // in memory: about 2.5 MB of text at the 125 characters of an average guest line
const TRIM_LINES = 1000;      // dropped at once from the front; a multiple of SEG_LINES
const MAX_LINE_CHARS = 4000;  // a longer line is cut (the longest guest line seen in a soak: 13,704 characters)
const SEG_LINES = 100;        // lines in one file on disk (about 12 KB)
const PERSIST_SEGS = 30;      // files on disk: the last 2,900 to 3,000 lines
const SAVE_MS = 1000;         // a crash takes the lines of up to the last second or two with it
const VERSION = 1;            // of CoopGuestLogPart's layout
const DIR = "..\\..\\XComGame\\Logs\\CoopGuestLog\\";   // beside Launch.log

var config string Session;        // the time this process kept its first line: "20261206-225421"
var config array<string> Lines;   // the kept lines, without their line feeds
var config int FirstLineNo;       // the number of Lines[0] in this process; a multiple of SEG_LINES
var config int FirstOffset;       // the offset of Lines[0]
var config int EndOffset;         // the offset after the last line's line feed
var config int AckedTo;           // the host has the stream before this offset (CoopGuestLogLink)
var config array<int> SegStarts;  // the offset of each segment's first line, from segment FirstLineNo / SEG_LINES

var config bool bPersist;         // this process is (or was) a co-op guest: its lines are saved
var config string Host;           // the host it joined last ("address:port")
var config int SavedEndNo;        // the lines before this number are on disk
var config bool bAckDirty;        // AckedTo changed since the last save
var config int LastSaveMs;        // the time of day of the last save, in ms
var config bool bSaveFailed;      // a save failed (logged once)
var config bool bTestNoDisk;      // test hook: script tests read and write no file

// The previous session (LoadPrevious): what a game of this guest that ended before the host had it left on disk
var config string PrevSession, PrevHost;
var config array<string> PrevLines;
var config int PrevFirstOffset, PrevEndOffset, PrevAckedTo;

// Text's place in the stream, so that each chunk of a send does not count from the first line again
var config bool bCursorPrev;
var config int CursorNo, CursorOffset;

// The `log macro (Globals.uci): the game's log, and the copy.
static function Line(coerce string S, optional name Tag)
{
	if (Tag == '')
	{
		LogInternal(S);
		Keep("ScriptLog", S);
	}
	else
	{
		LogInternal(S, Tag);
		Keep(string(Tag), S);
	}
}

static function Keep(string TagText, string S)
{
	local WorldInfo WI;
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec, Ms;
	local string Text;

	WI = class'WorldInfo'.static.GetWorldInfo();
	if (WI != none)
	{
		WI.GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
		Text = Two(Hour) $ ":" $ Two(Min) $ ":" $ Two(Sec) $ "." $ Right("00" $ MSec, 3);
		if (default.Session == "")
		{
			default.Session = Year $ Two(Month) $ Two(Day) $ "-" $ Two(Hour) $ Two(Min) $ Two(Sec);
		}
	}
	else
	{
		Text = "--:--:--.---";
	}
	Text $= " " $ TagText $ ": " $ S;
	if (Len(Text) > MAX_LINE_CHARS)
	{
		Text = Left(Text, MAX_LINE_CHARS) $ " [cut: " $ (Len(Text) - MAX_LINE_CHARS) $ " more characters]";
	}
	if ((default.FirstLineNo + default.Lines.Length) % SEG_LINES == 0)
	{
		default.SegStarts.AddItem(default.EndOffset);
	}
	default.Lines.AddItem(Text);
	default.EndOffset += Len(Text) + 1;
	if (default.Lines.Length >= MAX_LINES + TRIM_LINES)
	{
		Trim();
	}
	if (default.bPersist && WI != none)
	{
		Ms = ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
		if (SaveDue(Ms))
		{
			Save(Ms);
		}
	}
}

static function string Two(int N)
{
	return Right("0" $ N, 2);
}

// The oldest TRIM_LINES lines leave memory.
static function Trim()
{
	local int i, Chars;

	for (i = 0; i < TRIM_LINES; i++)
	{
		Chars += Len(default.Lines[i]) + 1;
	}
	default.Lines.Remove(0, TRIM_LINES);
	default.SegStarts.Remove(0, TRIM_LINES / SEG_LINES);
	default.FirstLineNo += TRIM_LINES;
	default.FirstOffset += Chars;
}

// The stream between two offsets of this session's copy (bPrev: the previous session's): whole lines with their line
// feeds, the first and the last cut where the offsets fall. "" when its start is no longer kept.
static function string Text(bool bPrev, int From, int To)
{
	local int Base, Count, No, Offset, Size, Start, Take;
	local string L, Out;

	Base = bPrev ? 0 : default.FirstLineNo;
	Count = bPrev ? default.PrevLines.Length : default.Lines.Length;
	No = Base;
	Offset = bPrev ? default.PrevFirstOffset : default.FirstOffset;
	if (default.bCursorPrev == bPrev && default.CursorNo >= Base && default.CursorNo - Base < Count
		&& default.CursorOffset >= Offset && default.CursorOffset <= From)
	{
		No = default.CursorNo;
		Offset = default.CursorOffset;
	}
	if (From < Offset)
	{
		return "";
	}
	while (Offset < To && No - Base < Count)
	{
		L = bPrev ? default.PrevLines[No - Base] : default.Lines[No - Base];
		Size = Len(L) + 1;
		if (Offset + Size > From)
		{
			default.bCursorPrev = bPrev;    // the next chunk starts in this line or after it
			default.CursorNo = No;
			default.CursorOffset = Offset;
			Start = Max(From - Offset, 0);
			Take = Min(To - Offset, Size) - Start;
			Out $= (Start + Take > Len(L)) ? (Mid(L, Start) $ Chr(10)) : Mid(L, Start, Take);
		}
		Offset += Size;
		No++;
	}
	return Out;
}

// The stream's offsets of this session's copy (bPrev: the previous session's).
static function int FirstOf(bool bPrev)
{
	return bPrev ? default.PrevFirstOffset : default.FirstOffset;
}

static function int EndOf(bool bPrev)
{
	return bPrev ? default.PrevEndOffset : default.EndOffset;
}

static function int AckedOf(bool bPrev)
{
	return bPrev ? default.PrevAckedTo : default.AckedTo;
}

static function string SessionOf(bool bPrev)
{
	return bPrev ? default.PrevSession : default.Session;
}

// The host has the stream before Offset (CoopGuestLogLink).
static function SetAcked(bool bPrev, int Offset)
{
	if (bPrev)
	{
		default.PrevAckedTo = Offset;
	}
	else
	{
		default.AckedTo = Offset;
		default.bAckDirty = true;
	}
}

// ---------------------------------------------------------------- disk

// CoopLink.GuestJoined: this process plays as a co-op guest of Address. The first time, the previous session comes from
// disk before this session's lines replace it there.
static function Activate(string Address)
{
	default.Host = Address;
	if (default.bPersist)
	{
		return;
	}
	if (default.Session == "")
	{
		default.Session = SessionNow();    // no line came with a world to tell the time
	}
	LoadPrevious(Address);
	default.bPersist = true;
	default.SavedEndNo = 0;
	Save(NowMs());
}

static function int NowMs()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
}

static function string SessionNow()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return Year $ Two(Month) $ Two(Day) $ "-" $ Two(Hour) $ Two(Min) $ Two(Sec);
}

// CoopLink's tick: the lines and the host's progress since the last save go to disk.
static function Tick()
{
	local int Ms;

	if (default.bPersist && (default.bAckDirty || default.SavedEndNo < default.FirstLineNo + default.Lines.Length))
	{
		Ms = NowMs();
		if (SaveDue(Ms))
		{
			Save(Ms);
		}
	}
}

static function bool SaveDue(int Ms)
{
	return Ms - default.LastSaveMs >= SAVE_MS || Ms < default.LastSaveMs;    // or past midnight
}

// Every segment with lines since the last save (the last one only when just AckedTo changed).
static function Save(int Ms)
{
	local int EndNo, FirstSeg, LastSeg, Seg;

	default.LastSaveMs = Ms;
	EndNo = default.FirstLineNo + default.Lines.Length;
	if (EndNo == 0 || (default.SavedEndNo >= EndNo && !default.bAckDirty) || default.bTestNoDisk)
	{
		return;
	}
	LastSeg = (EndNo - 1) / SEG_LINES;
	FirstSeg = Max(Max(Min(default.SavedEndNo, EndNo - 1) / SEG_LINES, LastSeg - PERSIST_SEGS + 1), default.FirstLineNo / SEG_LINES);
	for (Seg = FirstSeg; Seg <= LastSeg; Seg++)
	{
		SaveSegment(Seg);
	}
	default.SavedEndNo = EndNo;
	default.bAckDirty = false;
}

static function SaveSegment(int Seg)
{
	local CoopGuestLogPart Part;
	local int First, Last, i;

	Part = new class'CoopGuestLogPart';
	Part.Session = default.Session;
	Part.Host = default.Host;
	Part.SegNo = Seg;
	Part.AckedTo = default.AckedTo;
	Part.StartOffset = default.SegStarts[Seg - default.FirstLineNo / SEG_LINES];
	First = Seg * SEG_LINES - default.FirstLineNo;
	Last = Min(First + SEG_LINES, default.Lines.Length);
	for (i = First; i < Last; i++)
	{
		Part.Lines.AddItem(default.Lines[i]);
	}
	if (!class'Engine'.static.BasicSaveObject(Part, FileName(Seg % PERSIST_SEGS), false, VERSION) && !default.bSaveFailed)
	{
		default.bSaveFailed = true;
		LogInternal("could not save" @ FileName(Seg % PERSIST_SEGS) $ ": a crash takes this session's last lines with it", 'CoopGuestLog');
	}
}

static function string FileName(int Index)
{
	return DIR $ "Part" $ Index $ ".bin";
}

// The newest session on disk that is not this one, if Address hosted it and did not get all of it: the contiguous
// segments up to its last one become PrevLines.
static function LoadPrevious(string Address)
{
	local array<CoopGuestLogPart> Parts, Run;
	local CoopGuestLogPart Part;
	local string Newest;
	local int i, Seg, Offset;
	local bool bFound;

	for (i = 0; i < (default.bTestNoDisk ? 0 : PERSIST_SEGS); i++)
	{
		Part = new class'CoopGuestLogPart';
		if (class'Engine'.static.BasicLoadObject(Part, FileName(i), false, VERSION) && Part.Session != "" && Part.Session != default.Session)
		{
			Parts.AddItem(Part);
			if (Part.Session > Newest)
			{
				Newest = Part.Session;
			}
		}
	}
	ForgetPrevious();
	if (Parts.Length == 0)
	{
		return;
	}
	// the run of segments that ends at the newest session's last one
	Seg = -1;
	foreach Parts(Part)
	{
		if (Part.Session == Newest && Part.SegNo > Seg)
		{
			Seg = Part.SegNo;
		}
	}
	do
	{
		bFound = false;
		foreach Parts(Part)
		{
			if (Part.Session == Newest && Part.SegNo == Seg)
			{
				Run.InsertItem(0, Part);
				bFound = true;
				break;
			}
		}
		Seg--;
	} until (!bFound || Seg < 0);
	Offset = Run[0].StartOffset;
	foreach Run(Part)
	{
		default.PrevAckedTo = Max(default.PrevAckedTo, Part.AckedTo);
		for (i = 0; i < Part.Lines.Length; i++)
		{
			default.PrevLines.AddItem(Part.Lines[i]);
			Offset += Len(Part.Lines[i]) + 1;
		}
	}
	default.PrevSession = Newest;
	default.PrevHost = Run[Run.Length - 1].Host;
	default.PrevFirstOffset = Run[0].StartOffset;
	default.PrevEndOffset = Offset;
	`log("previous session" @ Newest @ "with" @ default.PrevHost $ ":" @ default.PrevLines.Length @ "lines on disk, the host has"
		@ Max(0, default.PrevAckedTo - default.PrevFirstOffset) @ "of their" @ (Offset - default.PrevFirstOffset) @ "characters"
		$ (default.PrevHost != Address ? "; not sent: this is another host" : ""),, 'CoopGuestLog');
	if (default.PrevHost != Address || default.PrevAckedTo >= default.PrevEndOffset)
	{
		ForgetPrevious();
	}
}

// CoopGuestLogLink.PauseMenu, the player's exit or quit: the lines since the last save go to disk now, before the game
// closes the connection or ends.
static function SaveNow()
{
	if (default.bPersist && class'WorldInfo'.static.GetWorldInfo() != none)
	{
		Save(NowMs());
	}
}

static function bool HasPrevious()
{
	return default.PrevSession != "";
}

static function ForgetPrevious()
{
	default.PrevSession = "";
	default.PrevHost = "";
	default.PrevLines.Length = 0;
	default.PrevFirstOffset = 0;
	default.PrevEndOffset = 0;
	default.PrevAckedTo = 0;
}
