//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestLogLink.uc
//  PURPOSE: A guest's game sends its kept log (CoopGuestLog) to the host, which writes it into its own Launch.log.
//
//           When: the host asks (the Co-op screen's Get logs, "CoopLogRequest"); at the next join after the
//           connection closed without a mission build behind it (a drop, the host or the guest leaving); and at the
//           first join of a game, the lines a previous game of this guest kept on disk for the same host and did not
//           get to send (a crash or a quit). A send covers the stream from what the host has (AckedTo) to the end
//           at its start; lines logged meanwhile go with the next one. The host shows a toast for a log it asked for
//           only; it logs the others.
//
//           How: "CoopLogChunk"(slot, session, offset, n, m, kind, text) carries CHUNK_CHARS characters of the
//           stream; the host answers each with "CoopLogAck"(slot, session, n). At most WINDOW chunks wait for an
//           answer, at most CHUNKS_PER_TICK go out per second, and none while a mission loads, the history pacer
//           sends or the connection is not there. A closed connection stops a send; it goes on from what the host
//           has at the next join.
//
//           Why the chunk size: a remote command of 809 bytes arrived, one of 1209 closed the connection on both
//           sides at once (CoopLogProbe, run 20261206-225421). A string goes as one byte per character, or two when
//           it has a character outside Latin-1 (UE3's FString archive), so 360 characters stay under 800 bytes.
//
//           The host writes each chunk as one line, "CoopGuestLog: player 1 (Bob) session 20261206-225421 chunk 3/9
//           at 720 (360 characters): <base64 of the UTF-8 text>". Base64, so that no line of a guest reads as a line
//           of the host's own game; tools/extract_guest_log.py rebuilds each guest's log from it.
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

// A chunk from the guest in Slot: one line in this game's log, the answer, and a line once the send is complete. A
// toast says so only for a send the host asked for (Get guests' logs); a guest sends by itself after each reconnect and
// at the first join after a crash, and a toast then would come with every reconnect.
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
			@ SecondsSince(default.RecvStartedAt[Slot]) @ "s",, 'CoopGuestLog');
		if (Kind == KIND_ASKED)
		{
			class'CoopRoster'.static.Toast(Name $ "'s log arrived:" @ default.RecvLines[Slot] @ "lines", Slot);
		}
		else
		{
			`log("no toast for player" @ Slot $ "'s log (" $ KindText(Kind)
				$ "): the guest sent it by itself; only a log the host asked for with Get guests' logs shows one",, 'CoopGuestLog');
		}
		default.RecvSession[Slot] = "";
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

// A send's reason, one word: the host asked, a join after a closed connection, or a previous game's lines it did not send
static function string KindText(int Kind)
{
	switch (Kind)
	{
	case KIND_DROP:
		return "reconnect";
	case KIND_PREVIOUS:
		return "unsent";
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
// sends what the host does not have yet.
static function Joined(string Address)
{
	class'CoopGuestLog'.static.Activate(Address);
	if (class'CoopGuestLog'.static.HasPrevious())
	{
		default.bPrevWanted = true;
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

// A guest with its slot, not reconnecting, no mission loading, nothing paced on the connection.
static function bool CanSend()
{
	return class'CoopRole'.static.IsGuest() && class'CoopRole'.default.AssignedSlot > 0
		&& !class'CoopLink'.default.bReconnecting && !class'CoopMissionLoading'.default.bActive
		&& !class'CoopHistoryPacer'.static.Active();
}

// The chunks the window and this second's budget allow; a new send when none runs and one is wanted.
static function Pump()
{
	if (!CanSend())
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
