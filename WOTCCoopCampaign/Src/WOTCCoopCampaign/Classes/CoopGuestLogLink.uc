//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestLogLink.uc
//  PURPOSE: A guest's game sends its kept log (CoopGuestLog) to the host, which writes it into its own Launch.log.
//
//           When, with no step by either player: at the end of every mission (the host's "CoopMissionReturning");
//           when the guest opens the pause menu, where a player leaves, and when it accepts Exit to Main Menu or Quit
//           to Desktop; at the next join after the connection closed without a mission build behind it (a drop, the
//           host or the guest leaving); at the first join after the native DLL reported a crash or an unclean exit of
//           the game before (CoopNative.AtMap); and at the first join of a game, the lines a previous game of this
//           guest kept on disk for the same host and did not get to send (a crash or a quit). The host can also ask
//           (the Co-op screen's Get guests' logs, a debug action: "CoopLogRequest"). A send covers the stream from
//           what the host has (AckedTo) to the end at its start; lines logged meanwhile go with the next one. The host
//           shows a toast for a log it asked for only, and logs one line for each log.
//
//           How: "CoopLogChunk"(slot, session, offset, n, m, kind, text) carries CHUNK_CHARS characters of the
//           stream; the host answers each with "CoopLogAck"(slot, session, n). At most WINDOW chunks wait for an
//           answer and at most CHUNKS_PER_TICK go out per second. A send waits (WaitReason) while the guest has no
//           slot or reconnects, a mission loads, this game or the host sends a history, and from a join or a map
//           load until this game told the host its map loaded ("CoopLoaded", MapLoaded): the busiest moments of the
//           link, such as the way back from a mission, when the host sends the campaign and the guest loads the
//           Avenger. A closed connection stops a send; it goes on from what the host has at the next join.
//
//           Why the chunk size: a remote command of 809 bytes arrived, one of 1209 closed the connection on both
//           sides at once (CoopLogProbe, run 20261206-225421). A string goes as one byte per character, or two when
//           it has a character outside Latin-1 (UE3's FString archive), so 360 characters stay under 800 bytes.
//
//           The host writes each chunk as one line, "CoopGuestLog: player 1 (Bob) session 20261206-225421 chunk 3/9
//           at 720 (360 characters): <base64 of the UTF-8 text>". Base64, so that no line of a guest reads as a line
//           of the host's own game. At the host's next start the native DLL decodes them into
//           CoopLogs\<date-time>\guest-<player>-<session>.log beside that game's Launch.log (tools\native\src\archive.rs);
//           tools/extract_guest_log.py does the same from any host log.
//---------------------------------------------------------------------------------------
class CoopGuestLogLink extends Object config(CoopCampaign);

const CHUNK_CHARS = 360;
const WINDOW = 4;
const CHUNKS_PER_TICK = 24;    // at most 8.6 KB/s
const ACK_SECONDS = 60;        // a send with no answer for this long stops
const MAX_PLAYERS = 4;
const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

// what a send is for (the chunk's kind)
const KIND_ASKED = 0;
const KIND_DROP = 1;
const KIND_PREVIOUS = 2;
const KIND_MISSION = 3;    // the host went back to the Avenger after a mission
const KIND_MENU = 4;       // the guest opened the pause menu
const KIND_LEAVE = 5;      // the guest accepted Exit to Main Menu or Quit to Desktop
const KIND_CRASH = 6;      // the first join after the native DLL reported a crash or an unclean exit

var config bool bInited;    // config only so the default may be written

// guest
var config bool bPrevWanted;      // the previous session waits to go out
var config bool bCurWanted;       // this session's new lines wait to go out ...
var config int CurKind;           // ... for this reason
var config bool bSending;
var config bool bSendPrev;        // the send is of the previous session
var config int SendKind;
var config string SendSession;
var config int SendFrom, SendEnd; // the stream the send covers
var config int SendChunks, SentN, AckedN;
var config int StartedAt, LastAckAt;    // CoopMissionLoading.ClockSeconds
var config int Budget;            // chunks this second may still send
var config bool bMapReady;        // this game told the host its map loaded, with no join or map load since
var config bool bCrashSeen;       // the native DLL reported a crash or an unclean exit; no join since
var config string WaitWhy;        // why the wanted send waits, as logged last ("": it may go)

// host: whole guest logs this game received (the harness's @waitguestlogs)
var config int LogsIn;

// host, by slot: the send under way
var config array<string> RecvSession;
var config array<int> RecvNext, RecvChunks, RecvChars, RecvLines, RecvStartedAt, RecvKind;

static function Init()
{
	local CoopGuestLogLink Link;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Link = new class'CoopGuestLogLink';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Link.OnRemoteCommand);
}

// ---------------------------------------------------------------- host

// The Co-op screen's Get logs: every guest sends the lines of its game the host does not have yet.
static function AskGuests()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(0, Params);    // 0: every guest
	`XCOMNETMANAGER.SendRemoteCommand("CoopLogRequest", Params);
	`log("host: asked" @ class'CoopRole'.default.ConnectedSlots.Length @ "guest(s) for their logs",, 'CoopGuestLog');
	class'CoopRoster'.static.Toast("Asked the guests for their logs");
}

// A chunk from the guest in Slot: one line in this game's log, the answer, and one line once the send is complete. A
// toast says so only for a send the host asked for (Get guests' logs); a guest sends by itself after each mission, at
// the pause menu, after a reconnect and after a crash, and a toast then would come with each of them.
static function Received(int Slot, string Session, int Offset, int N, int Chunks, int Kind, string Text)
{
	local string Name, Encoded;
	local int Feeds;

	if (Slot < 1 || Slot >= MAX_PLAYERS)
	{
		return;
	}
	if (default.RecvSession.Length < MAX_PLAYERS)
	{
		default.RecvSession.Length = MAX_PLAYERS;
		default.RecvNext.Length = MAX_PLAYERS;
		default.RecvChunks.Length = MAX_PLAYERS;
		default.RecvChars.Length = MAX_PLAYERS;
		default.RecvLines.Length = MAX_PLAYERS;
		default.RecvStartedAt.Length = MAX_PLAYERS;
		default.RecvKind.Length = MAX_PLAYERS;
	}
	Name = class'CoopRoster'.static.DisplayName(Slot);
	if (N == 1)
	{
		if (default.RecvSession[Slot] != "")
		{
			`log("player" @ Slot @ "session" @ default.RecvSession[Slot] $ ": the last send stopped after chunk"
				@ (default.RecvNext[Slot] - 1) $ "/" $ default.RecvChunks[Slot],, 'CoopGuestLog');
		}
		default.RecvChars[Slot] = 0;
		default.RecvLines[Slot] = 0;
		default.RecvStartedAt[Slot] = class'CoopMissionLoading'.static.ClockSeconds();
		default.RecvKind[Slot] = Kind;
	}
	else if (Session != default.RecvSession[Slot] || N != default.RecvNext[Slot])
	{
		`log("player" @ Slot @ "session" @ Session $ ": chunk" @ N $ "/" $ Chunks @ "came after"
			@ (default.RecvSession[Slot] == "" ? "none" : default.RecvSession[Slot] @ "chunk" @ (default.RecvNext[Slot] - 1))
			$ ": chunks missing",, 'CoopGuestLog');
	}
	default.RecvSession[Slot] = Session;
	default.RecvChunks[Slot] = Chunks;
	default.RecvNext[Slot] = N + 1;
	Encoded = Base64(Text, Feeds);
	default.RecvChars[Slot] += Len(Text);
	default.RecvLines[Slot] += Feeds;
	// not `log: the guest's lines stay out of this game's own copy (CoopGuestLog)
	LogInternal("player" @ Slot @ "(" $ Name $ ") session" @ Session @ "chunk" @ N $ "/" $ Chunks @ "at" @ Offset
		@ "(" $ Len(Text) @ "characters):" @ Encoded, 'CoopGuestLog');
	Answer(Slot, Session, N);
	if (N == Chunks)
	{
		`log("player" @ Slot @ "(" $ Name $ ") session" @ Session $ ": got its log (" $ KindText(default.RecvKind[Slot]) $ "):"
			@ Chunks @ "chunk(s)," @ default.RecvChars[Slot] @ "characters," @ default.RecvLines[Slot] @ "lines in"
			@ SecondsSince(default.RecvStartedAt[Slot]) @ "s"
			$ (Kind == KIND_ASKED ? "; a toast says so" : "; no toast: the guest's game sent it by itself"),, 'CoopGuestLog');
		if (Kind == KIND_ASKED)
		{
			class'CoopRoster'.static.Toast(Name $ "'s log arrived:" @ default.RecvLines[Slot] @ "lines", Slot);
		}
		default.RecvSession[Slot] = "";
		default.LogsIn++;
	}
}

static function Answer(int Slot, string Session, int N)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Session, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopLogAck", Params);
}

// A send's reason in a few words: the host asked, a join after a closed connection, a previous game's lines it did not
// send, the end of a mission, the pause menu, the player's exit, the first join after a crash
static function string KindText(int Kind)
{
	switch (Kind)
	{
	case KIND_DROP:
		return "reconnect";
	case KIND_PREVIOUS:
		return "unsent";
	case KIND_MISSION:
		return "mission end";
	case KIND_MENU:
		return "pause menu";
	case KIND_LEAVE:
		return "leaving";
	case KIND_CRASH:
		return "after a crash";
	}
	return "asked";
}

// Base64 of Text's UTF-8; Feeds: its line feeds.
static function string Base64(string Text, out int Feeds)
{
	local array<int> Bytes;
	local int i, Code, B0, B1, B2, Count;
	local string Out;

	Feeds = 0;
	for (i = 0; i < Len(Text); i++)
	{
		Code = Asc(Mid(Text, i, 1));
		if (Code < 0x80)
		{
			Bytes.AddItem(Code);
			if (Code == 10)
			{
				Feeds++;
			}
		}
		else if (Code < 0x800)
		{
			Bytes.AddItem(0xC0 | (Code >> 6));
			Bytes.AddItem(0x80 | (Code & 0x3F));
		}
		else
		{
			Bytes.AddItem(0xE0 | ((Code >> 12) & 0x0F));
			Bytes.AddItem(0x80 | ((Code >> 6) & 0x3F));
			Bytes.AddItem(0x80 | (Code & 0x3F));
		}
	}
	Count = Bytes.Length;
	for (i = 0; i < Count; i += 3)
	{
		B0 = Bytes[i];
		B1 = i + 1 < Count ? Bytes[i + 1] : 0;
		B2 = i + 2 < Count ? Bytes[i + 2] : 0;
		Out $= Mid(ALPHABET, B0 >> 2, 1) $ Mid(ALPHABET, ((B0 & 3) << 4) | (B1 >> 4), 1)
			$ (i + 1 < Count ? Mid(ALPHABET, ((B1 & 15) << 2) | (B2 >> 6), 1) : "=")
			$ (i + 2 < Count ? Mid(ALPHABET, B2 & 63, 1) : "=");
	}
	return Out;
}

// ---------------------------------------------------------------- guest

// CoopLink.GuestJoined: the first join of this game loads the previous session for this host; a join after a drop
// sends what the host does not have yet, and the first join after a crash this game's lines. The host sends its
// campaign or its mission next and this game loads it, so every send waits for the map (MapLoaded).
static function Joined(string Address)
{
	class'CoopGuestLog'.static.Activate(Address);
	default.bMapReady = false;
	if (class'CoopGuestLog'.static.HasPrevious())
	{
		default.bPrevWanted = true;
	}
	if (default.bCrashSeen)
	{
		default.bCrashSeen = false;
		Want(KIND_CRASH);
		`log("guest: the native DLL reported that the last game crashed or did not end cleanly: this game's log goes to the host",, 'CoopGuestLog');
	}
	if (default.bPrevWanted || default.bCurWanted || default.bSending)
	{
		class'CoopLinkTimer'.static.Ensure();
	}
	Pump();
}

// CoopLink.GuestLostHost: the connection to the host closed. A close for a mission build (bPlanned) only stops a
// send, which goes on at the reconnect; any other close sends this session's new lines at the next join.
static function HostLost(bool bPlanned)
{
	if (default.bSending)
	{
		StopSend("the connection closed", true);
	}
	if (!bPlanned)
	{
		Want(KIND_DROP);
	}
}

// CoopRoster.GuestLoading: this game told the host that it loads a map (bLoaded false) or that its map loaded.
static function MapLoaded(bool bLoaded)
{
	default.bMapReady = bLoaded;
}

// CoopNative.AtMap: an event of the native DLL. A crash or an unclean exit of the game before sends this game's log at
// the next join (Joined); the log holds the event's line.
static function NativeEvent(string Event)
{
	if (Left(Event, 6) == "crash " || Left(Event, 14) == "unclean exits=")
	{
		default.bCrashSeen = true;
	}
}

// CoopTacticalNet, "CoopMissionReturning": the mission ended. The send goes once this game is back on the Avenger.
static function MissionEnded()
{
	if (class'CoopRole'.static.IsGuest())
	{
		Want(KIND_MISSION);
	}
}

// UIScreenListener_CoopPauseMenu: the guest opened the pause menu (bLeave false), where a player leaves, or accepted
// Exit to Main Menu or Quit to Desktop (bLeave). The lines go to disk at once: the connection closes 0.15 to 0.5 s after
// the answer, and what is not sent by then goes at the next join to this host as the previous session.
static function PauseMenu(bool bLeave)
{
	if (!class'CoopRole'.static.IsGuest())
	{
		return;
	}
	Want(bLeave ? KIND_LEAVE : KIND_MENU);
	Pump();
	if (bLeave)
	{
		class'CoopGuestLog'.static.SaveNow();
	}
}

static function Want(int Kind)
{
	if (!default.bCurWanted || Kind == KIND_ASKED)
	{
		default.CurKind = Kind;
	}
	default.bCurWanted = true;
}

// CoopLink's tick, every second
static function Tick()
{
	class'CoopGuestLog'.static.Tick();
	default.Budget = CHUNKS_PER_TICK;
	if (default.bSending && default.SentN > default.AckedN && SecondsSince(default.LastAckAt) >= ACK_SECONDS)
	{
		StopSend("no answer from the host in" @ ACK_SECONDS @ "s", false);
	}
	Pump();
}

static function int SecondsSince(int At)
{
	local int Seconds;

	Seconds = class'CoopMissionLoading'.static.ClockSeconds() - At;
	return Seconds < 0 ? Seconds + 86400 : Seconds;    // past midnight
}

// Why a send this game wants waits now; "" when it may go. The order is the order a player's trip clears them in.
static function string WaitReason()
{
	if (!class'CoopRole'.static.IsGuest() || class'CoopRole'.default.AssignedSlot <= 0)
	{
		return "this game has no slot from a host";
	}
	if (class'CoopLink'.default.bReconnecting)
	{
		return "this game reconnects to the host";
	}
	if (class'CoopMissionLoading'.default.bActive)
	{
		return "a mission loads";
	}
	if (class'CoopHistoryPacer'.static.Active())
	{
		return "this game sends a history";
	}
	if (HostSends())
	{
		return "the host sends a history (" $ class'CoopStatusLine'.default.ProgressDone $ " of"
			@ class'CoopStatusLine'.default.ProgressTotal @ "pieces in)";
	}
	if (!default.bMapReady)
	{
		return "this game has not told the host that its map loaded since the join or its last map change";
	}
	return "";
}

// A batch of the host's history came in the last PROGRESS_STALE_SECONDS and the transfer's last piece has not
// (CoopHistoryMark, CoopStatusLine.NoteProgress). A transfer whose connection closed counts until then.
static function bool HostSends()
{
	return class'CoopStatusLine'.default.ProgressDone < class'CoopStatusLine'.default.ProgressTotal
		&& class'CoopDropWait'.static.Since(class'CoopStatusLine'.default.ProgressAt) <= class'CoopStatusLine'.const.PROGRESS_STALE_SECONDS;
}

static function bool Wanted()
{
	return default.bSending || default.bCurWanted || (default.bPrevWanted && class'CoopGuestLog'.static.HasPrevious());
}

// The chunks the window and this second's budget allow; a new send when none runs and one is wanted. A wanted send
// that waits logs why, once per reason.
static function Pump()
{
	local string Why;

	if (!Wanted())
	{
		default.WaitWhy = "";
		return;
	}
	Why = WaitReason();
	if (Why != default.WaitWhy)
	{
		if (Why != "")
		{
			`log("guest: the log send (" $ KindText(Waiting()) $ ") waits:" @ Why,, 'CoopGuestLog');
		}
		else
		{
			`log("guest: the log send (" $ KindText(Waiting()) $ ") goes on; it waited:" @ default.WaitWhy,, 'CoopGuestLog');
		}
		default.WaitWhy = Why;
	}
	if (Why != "")
	{
		return;
	}
	if (!default.bSending)
	{
		if (default.bPrevWanted && class'CoopGuestLog'.static.HasPrevious())
		{
			Start(true, KIND_PREVIOUS);
		}
		else if (default.bCurWanted)
		{
			Start(false, default.CurKind);
		}
	}
	while (default.bSending && default.SentN < default.SendChunks && default.SentN - default.AckedN < WINDOW && default.Budget > 0)
	{
		SendChunk(default.SentN + 1);
	}
}

// The kind of the send under way or of the one that goes next
static function int Waiting()
{
	if (default.bSending)
	{
		return default.SendKind;
	}
	return (default.bPrevWanted && class'CoopGuestLog'.static.HasPrevious()) ? KIND_PREVIOUS : default.CurKind;
}

static function Start(bool bPrev, int Kind)
{
	local int Acked;

	if (bPrev)
	{
		default.bPrevWanted = false;
	}
	else
	{
		default.bCurWanted = false;
	}
	Acked = class'CoopGuestLog'.static.AckedOf(bPrev);
	default.bSending = true;
	default.bSendPrev = bPrev;
	default.SendKind = Kind;
	default.SendSession = class'CoopGuestLog'.static.SessionOf(bPrev);
	default.SendFrom = Max(Acked, class'CoopGuestLog'.static.FirstOf(bPrev));
	default.SendEnd = class'CoopGuestLog'.static.EndOf(bPrev);
	default.SendChunks = Max(1, (default.SendEnd - default.SendFrom + CHUNK_CHARS - 1) / CHUNK_CHARS);
	default.SentN = 0;
	default.AckedN = 0;
	default.StartedAt = class'CoopMissionLoading'.static.ClockSeconds();
	default.LastAckAt = default.StartedAt;
	`log("guest: sending log" @ default.SendSession @ "(" $ KindText(Kind) $ "):"
		@ (default.SendEnd - default.SendFrom) @ "characters in" @ default.SendChunks @ "chunk(s) from offset" @ default.SendFrom
		$ (default.SendFrom > Acked ? "; the" @ (default.SendFrom - Acked) @ "characters before it are no longer kept" : ""),, 'CoopGuestLog');
}

static function SendChunk(int N)
{
	local array<byte> Params;
	local string Text;
	local int From, To;

	From = default.SendFrom + (N - 1) * CHUNK_CHARS;
	To = Min(From + CHUNK_CHARS, default.SendEnd);
	Text = class'CoopGuestLog'.static.Text(default.bSendPrev, From, To);
	if (Len(Text) != To - From)
	{
		StopSend("the lines of chunk" @ N @ "are no longer kept", false);
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.AssignedSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(default.SendSession, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(From, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.SendChunks, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.SendKind, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopLogChunk", Params);
	default.SentN = N;
	default.Budget--;
}

// The host's answer to chunk N of the send of Session to this guest's slot
static function Acked(int Slot, string Session, int N)
{
	if (!default.bSending || Slot != class'CoopRole'.default.AssignedSlot || Session != default.SendSession || N != default.AckedN + 1)
	{
		return;
	}
	default.AckedN = N;
	default.LastAckAt = class'CoopMissionLoading'.static.ClockSeconds();
	class'CoopGuestLog'.static.SetAcked(default.bSendPrev, Min(default.SendFrom + N * CHUNK_CHARS, default.SendEnd));
	if (N == default.SendChunks)
	{
		default.bSending = false;
		`log("guest: sent log" @ default.SendSession @ "(" $ KindText(default.SendKind) $ "):"
			@ (default.SendEnd - default.SendFrom) @ "characters in" @ N @ "chunk(s) in" @ SecondsSince(default.StartedAt) @ "s",, 'CoopGuestLog');
		if (default.bSendPrev)
		{
			class'CoopGuestLog'.static.ForgetPrevious();
		}
	}
	Pump();
}

// A send stops; bResume: it goes on from what the host has at the next chance.
static function StopSend(string Why, bool bResume)
{
	`log("guest: stopped sending log" @ default.SendSession @ "(" $ KindText(default.SendKind) $ ")"
		@ "after" @ default.AckedN $ "/" $ default.SendChunks @ "chunk(s) answered:" @ Why,, 'CoopGuestLog');
	default.bSending = false;
	if (bResume && default.bSendPrev)
	{
		default.bPrevWanted = true;
	}
	else if (bResume)
	{
		Want(default.SendKind);
	}
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, Offset, N, Chunks, Kind;
	local string Session, Text;

	switch (Command)
	{
	case "CoopLogRequest":
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsGuest() && (Slot == 0 || Slot == class'CoopRole'.default.AssignedSlot))
		{
			`log("guest: the host asked for this game's log",, 'CoopGuestLog');
			Want(KIND_ASKED);
			Pump();
		}
		break;
	case "CoopLogChunk":
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Session = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Offset = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		N = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Chunks = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Text = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		if (!class'CoopRole'.static.IsGuest())
		{
			Received(Slot, Session, Offset, N, Chunks, Kind, Text);
		}
		break;
	case "CoopLogAck":
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Session = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		N = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Acked(Slot, Session, N);
		break;
	}
}
