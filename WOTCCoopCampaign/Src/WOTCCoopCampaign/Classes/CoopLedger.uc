//---------------------------------------------------------------------------------------
//  FILE:    CoopLedger.uc
//  PURPOSE: Exactly-once delivery of a guest's mission orders across a quiet rejoin (CoopQuietLink).
//           Why: a guest's link to the host can fail one way, so that what the guest sends is lost while the host's
//           sends still arrive (live game 2026-12-05: nothing of the guest's reached the host after its presence). The
//           guest then makes a new connection, and what the old one lost must reach the host once, not twice and not
//           never: the host may have applied an order whose answer was lost (case 2), or never got it (case 1).
//           How: in a mission, every order a guest sends to the host (token request, withdrawal and return, ready, shown,
//           kept order, feed entry, kismet state, history ack) and every send of its turn frames gets the guest's next
//           number (Seq, one counter per game process). "CoopSeq"(slot, seq, command, frame end, resend) goes right
//           before the command; for turn frames it goes before the history and names the history's length. The guest
//           keeps each entry until the host's beat echoes a number at or above it (CoopHeartbeat: "slot:beat:echo").
//           The host applies a command only when its number is above the highest it applied for that slot (Fresh), and
//           keeps that number through a quiet drop. Turn frames count as applied once the host's history holds the
//           frame end; the echo stays below the oldest frames send not applied yet.
//           After a quiet rejoin the guest sends every entry above the last echo again, in order (Resend). The host
//           drops a command it applied (it logs that), and answers a frames entry with "CoopFramesHave" (its history
//           holds them: the guest takes that as their ack) or "CoopFramesWanted" (the guest sends its whole history,
//           which the host takes in place of a partial one). The entries after a frames entry wait for that answer,
//           so that they reach the host after the frames, as they did the first time. Then "CoopRejoined"(slot,
//           frames) tells the host the ledger is in.
//           The engine applies a received history before script sees it, so the host decides on frames before they
//           come again, never after.
//           A plain Object (delegates on the network manager must not point at Actors); the state lives in class
//           defaults.
//---------------------------------------------------------------------------------------
class CoopLedger extends Object config(CoopCampaign);

const KIND_FRAMES = "frames";

struct LedgerEntry
{
	var int Seq;
	var string Command;      // the remote command, or KIND_FRAMES for a send of turn frames
	var array<byte> Params;  // the command's parameters
	var int FrameEnd;        // turn frames: the length of the history they were sent with
};

// runtime state (config only so the defaults may be written)
var config bool bInited;
// guest
var config int NextSeq;                 // the last number given (never reset in a game process)
var config int EchoedSeq;               // the highest number the host echoed
var config array<LedgerEntry> Entries;  // sent, not echoed yet, oldest first
var config int ResendWait;              // a send again waits for the host's answer to this frames entry (0 = none)
// host
var config array<int> AppliedSlots;     // per slot: the highest number applied
var config array<int> AppliedSeqs;
var config int PendingSlot;             // the last "CoopSeq" of a command, for the command that follows it
var config int PendingSeq;
var config string PendingCommand;
var config array<int> FrameSlots;       // turn frames announced and not in this game's history yet: slot, number, end
var config array<int> FrameSeqs;
var config array<int> FrameEnds;
var config array<int> FrozenSlots;      // test (@holdack N rejoin): the echo of these slots stays where it was
var config array<int> FrozenEchoes;
var config bool bTestNoDedupe;          // test (@ledgerbreak dedupe): the host applies a number again
var config bool bTestNoResend;          // test (@ledgerbreak resend): the guest sends nothing again after a rejoin

static function Init()
{
	local CoopLedger Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopLedger';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// ---------------------------------------------------------------- guest

// A guest in a running mission: its orders to the host are numbered.
static function bool Sequenced()
{
	return class'CoopRole'.default.AssignedSlot > 0 && class'CoopQuietLink'.static.InMission();
}

// Any machine: Command goes out; a guest in a mission numbers it and keeps it until the host echoes it. While a quiet
// rejoin runs, the entry waits for it (Resend).
static function Send(string Command, array<byte> Params)
{
	local LedgerEntry Entry;

	if (!Sequenced())
	{
		`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
		return;
	}
	default.NextSeq++;
	Entry.Seq = default.NextSeq;
	Entry.Command = Command;
	Entry.Params = Params;
	default.Entries.AddItem(Entry);
	if (class'CoopQuietLink'.static.Rejoining() || default.ResendWait > 0)
	{
		`log("ledger:" @ Command @ "seq" @ Entry.Seq @ "waits for the rejoin",, 'CoopLedger');
		return;
	}
	SendEntry(Entry, false);
}

// Guest (CoopTacticalNet.SendTurnFrames): its turn frames go out next, in a history of FrameEnd frames.
static function Frames(int FrameEnd)
{
	local LedgerEntry Entry;

	if (!Sequenced())
	{
		return;
	}
	default.NextSeq++;
	Entry.Seq = default.NextSeq;
	Entry.Command = KIND_FRAMES;
	Entry.FrameEnd = FrameEnd;
	default.Entries.AddItem(Entry);
	if (class'CoopQuietLink'.static.Rejoining() || default.ResendWait > 0)
	{
		`log("ledger: frames seq" @ Entry.Seq @ "wait for the rejoin",, 'CoopLedger');
		return;
	}
	SendEntry(Entry, false);
}

// "CoopSeq"(slot, seq, command, frame end, resend), then the command itself (none for turn frames: their history
// follows, or the host asks for it).
static function SendEntry(LedgerEntry Entry, bool bResend)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.AssignedSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Entry.Seq, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Entry.Command, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Entry.FrameEnd, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bResend ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSeq", Params);
	if (Entry.Command != KIND_FRAMES)
	{
		`XCOMNETMANAGER.SendRemoteCommand(Entry.Command, Entry.Params);
	}
}

// Guest, at each beat of the host: the host applied everything up to Seq (-1: the beat carries no echo for this game).
static function Echoed(int Seq)
{
	local int Dropped;

	if (Seq <= default.EchoedSeq)
	{
		return;
	}
	default.EchoedSeq = Seq;
	while (default.Entries.Length > 0 && default.Entries[0].Seq <= Seq)
	{
		default.Entries.Remove(0, 1);
		Dropped++;
	}
	if (Dropped > 0)
	{
		`log("ledger: the host applied up to seq" @ Seq $ ";" @ default.Entries.Length @ "entries wait for it",, 'CoopLedger');
	}
}

// Guest (CoopQuietLink.Rejoined): the host took this game back on a new connection. Every entry above the last echo goes
// out again in order (ResendAbove).
static function Resend()
{
	if (default.bTestNoResend)
	{
		`log("test: the ledger sends nothing again (@ledgerbreak resend);" @ default.Entries.Length @ "entries kept",, 'CoopLedger');
		Rejoined();
		return;
	}
	`log("ledger: sending again the" @ default.Entries.Length @ "entries above seq" @ default.EchoedSeq,, 'CoopLedger');
	ResendAbove(default.EchoedSeq);
}

// The entries above Seq, in order, up to and with the first frames entry: the rest waits for the host's answer to it
// (FramesHave, FramesWanted). Then "CoopRejoined"(slot, frames): the host sends its history if it holds frames this
// game lacks.
static function ResendAbove(int Seq)
{
	local LedgerEntry Entry;

	default.ResendWait = 0;
	foreach default.Entries(Entry)
	{
		if (Entry.Seq <= Seq)
		{
			continue;
		}
		SendEntry(Entry, true);
		`log("ledger: sent again seq" @ Entry.Seq @ "(" $ Entry.Command $ ")",, 'CoopLedger');
		if (Entry.Command == KIND_FRAMES)
		{
			default.ResendWait = Entry.Seq;
			return;
		}
	}
	Rejoined();
}

static function Rejoined()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.AssignedSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(`XCOMHISTORY.GetNumGameStates(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopRejoined", Params);
}

// Guest: a new slot from a join that was not quiet. The host counts this game's numbers from there; nothing older is sent again.
static function GuestJoined()
{
	if (default.Entries.Length > 0)
	{
		`log("ledger: a new join: dropped" @ default.Entries.Length @ "entries the host does not wait for",, 'CoopLedger');
	}
	default.Entries.Length = 0;
	default.EchoedSeq = 0;
	default.ResendWait = 0;
}

// Guest, "CoopFramesHave"(slot, seq): the host's history holds the frames of entry Seq. They count as acknowledged: the
// ack of their send went down with the old connection.
static function FramesHave(int Seq)
{
	local CoopTacticalRuleset Rules;

	DropEntry(Seq);
	if (!class'CoopTacticalNet'.default.bFramesUnacked)
	{
		`log("ledger: the host holds the frames of seq" @ Seq,, 'CoopLedger');
	}
	else
	{
		class'CoopTacticalNet'.default.bFramesUnacked = false;
		`log("ledger: the host holds the frames of seq" @ Seq $ ": taken as their ack",, 'CoopLedger');
		Rules = CoopTacticalRuleset(`TACTICALRULES);
		if (Rules != none)
		{
			Rules.OnHistoryAck(class'CoopRole'.default.AssignedSlot);
		}
	}
	if (Seq == default.ResendWait)
	{
		ResendAbove(Seq);
	}
}

// Guest, "CoopFramesWanted"(slot, seq): the host lacks the frames of entry Seq. This game's whole history holds them,
// and the host takes it in place of a partial one (CoopTacticalNet.OnReceiveHistory); its ack ends the wait for them.
static function FramesWanted(int Seq)
{
	`log("ledger: the host lacks the frames of seq" @ Seq $ ": this game's whole history goes out ("
		$ `XCOMHISTORY.GetNumGameStates() @ "frames)",, 'CoopLedger');
	`XCOMNETMANAGER.SendHistory(`XCOMHISTORY, `XEVENTMGR);
	class'CoopHistoryPacer'.static.TakeOver();
	class'CoopTacticalNet'.default.bFramesUnacked = true;
	if (Seq == default.ResendWait)
	{
		ResendAbove(Seq);    // after the history on the channel: the host reads them after it
	}
}

static function DropEntry(int Seq)
{
	local int i;

	for (i = default.Entries.Length - 1; i >= 0; i--)
	{
		if (default.Entries[i].Seq == Seq)
		{
			default.Entries.Remove(i, 1);
		}
	}
}

// ---------------------------------------------------------------- host

static function int AppliedSeq(int Slot)
{
	local int i;

	i = default.AppliedSlots.Find(Slot);
	return i != INDEX_NONE ? default.AppliedSeqs[i] : 0;
}

static function SetApplied(int Slot, int Seq)
{
	local int i;

	i = default.AppliedSlots.Find(Slot);
	if (i == INDEX_NONE)
	{
		default.AppliedSlots.AddItem(Slot);
		default.AppliedSeqs.AddItem(Seq);
	}
	else if (Seq > default.AppliedSeqs[i])
	{
		default.AppliedSeqs[i] = Seq;
	}
}

// Host: the number its beat echoes for Slot: the highest applied, below the oldest frames send not in the history yet.
static function int EchoFor(int Slot)
{
	local int Echo, i;

	i = default.FrozenSlots.Find(Slot);
	if (i != INDEX_NONE)
	{
		return default.FrozenEchoes[i];
	}
	Echo = AppliedSeq(Slot);
	for (i = 0; i < default.FrameSlots.Length; i++)
	{
		if (default.FrameSlots[i] == Slot)
		{
			Echo = Min(Echo, default.FrameSeqs[i] - 1);
		}
	}
	return Echo;
}

// Host: a command of guest Slot came in. True when it is to be applied: it carries no number (CoopSeq) or one above
// what this game applied for the slot. A number at or below is a command sent again after a quiet rejoin, which this game
// applied before its answer was lost: it is dropped.
static function bool Fresh(int Slot, string Command)
{
	local int Seq;

	if (default.PendingSlot != Slot || default.PendingCommand != Command)
	{
		return true;
	}
	Seq = default.PendingSeq;
	default.PendingSlot = -1;
	default.PendingCommand = "";
	if (Seq <= AppliedSeq(Slot))
	{
		if (default.bTestNoDedupe)
		{
			`log("test: applied" @ Command @ "seq" @ Seq @ "of player" @ Slot @ "again (@ledgerbreak dedupe)",, 'CoopLedger');
			return true;
		}
		`log("ledger: dropped" @ Command @ "seq" @ Seq @ "of player" @ Slot $ ": applied before (up to seq" @ AppliedSeq(Slot) $ ")",, 'CoopLedger');
		return false;
	}
	SetApplied(Slot, Seq);
	return true;
}

// Host, "CoopSeq" of turn frames: Seq of guest Slot sent a history of End frames. A first send's history follows; a send
// again after a rejoin gets an answer: the frames are here, or the guest sends its whole history.
static function TakeFrames(int Slot, int Seq, int End, bool bResend)
{
	local int i;
	local bool bHave;

	for (i = 0; i < default.FrameSeqs.Length && !(default.FrameSlots[i] == Slot && default.FrameSeqs[i] == Seq); i++)
	{
	}
	bHave = `XCOMHISTORY.GetNumGameStates() >= End || (Seq <= AppliedSeq(Slot) && i == default.FrameSeqs.Length);
	if (bResend && bHave && !default.bTestNoDedupe)
	{
		if (i < default.FrameSeqs.Length)
		{
			RemoveFrames(i);
		}
		`log("ledger: dropped the frames seq" @ Seq @ "of player" @ Slot @ "sent again: this game holds them ("
			$ `XCOMHISTORY.GetNumGameStates() @ "frames, theirs end at" @ End $ ")",, 'CoopLedger');
		SendFramesAnswer("CoopFramesHave", Slot, Seq);
		SetApplied(Slot, Seq);
		return;
	}
	if (i == default.FrameSeqs.Length)
	{
		default.FrameSlots.AddItem(Slot);
		default.FrameSeqs.AddItem(Seq);
		default.FrameEnds.AddItem(End);
	}
	SetApplied(Slot, Seq);
	if (bResend)
	{
		`log("ledger: the frames seq" @ Seq @ "of player" @ Slot @ "are not here (" $ `XCOMHISTORY.GetNumGameStates()
			@ "frames, theirs end at" @ End $ "): asked for its whole history",, 'CoopLedger');
		SendFramesAnswer("CoopFramesWanted", Slot, Seq);
	}
}

static function SendFramesAnswer(string Command, int Slot, int Seq)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Seq, Params);
	`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
}

static function RemoveFrames(int i)
{
	default.FrameSlots.Remove(i, 1);
	default.FrameSeqs.Remove(i, 1);
	default.FrameEnds.Remove(i, 1);
}

// Host (CoopTacticalNet): a history from a guest is in. Every frames send it holds counts as applied.
static function HistoryApplied()
{
	local int Frames, i;

	Frames = `XCOMHISTORY.GetNumGameStates();
	for (i = default.FrameSeqs.Length - 1; i >= 0; i--)
	{
		if (Frames >= default.FrameEnds[i])
		{
			`log("ledger: frames seq" @ default.FrameSeqs[i] @ "of player" @ default.FrameSlots[i] @ "applied ("
				$ Frames @ "frames)",, 'CoopLedger');
			RemoveFrames(i);
		}
	}
}

// Host: a join of Slot that was not quiet (CoopRole.SlotConnected): a new game, or one that left the map, counts
// from 0, and nothing of the slot's earlier game waits.
static function ForgetSlot(int Slot)
{
	local int i;

	i = default.AppliedSlots.Find(Slot);
	if (i != INDEX_NONE)
	{
		default.AppliedSlots.Remove(i, 1);
		default.AppliedSeqs.Remove(i, 1);
	}
	for (i = default.FrameSlots.Length - 1; i >= 0; i--)
	{
		if (default.FrameSlots[i] == Slot)
		{
			RemoveFrames(i);
		}
	}
	Thaw(Slot);
	if (default.PendingSlot == Slot)
	{
		default.PendingSlot = -1;
		default.PendingCommand = "";
	}
}

// Test (@holdack N rejoin): the echo of every guest connected now stays at its value until that guest rejoins.
static function FreezeEchoes()
{
	local int Slot, Echo;

	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (default.FrozenSlots.Find(Slot) == INDEX_NONE)
		{
			// EchoFor reads the frozen value once the slot is in FrozenSlots
			Echo = EchoFor(Slot);
			default.FrozenSlots.AddItem(Slot);
			default.FrozenEchoes.AddItem(Echo);
			`log("test: the echo of player" @ Slot @ "stays at seq" @ Echo,, 'CoopLedger');
		}
	}
}

static function Thaw(int Slot)
{
	local int i;

	i = default.FrozenSlots.Find(Slot);
	if (i != INDEX_NONE)
	{
		default.FrozenSlots.Remove(i, 1);
		default.FrozenEchoes.Remove(i, 1);
	}
}

// ---------------------------------------------------------------- both

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, Seq, End;
	local string Kind;
	local bool bResend;

	if (Command != "CoopSeq" && Command != "CoopRejoined" && Command != "CoopFramesHave" && Command != "CoopFramesWanted")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (Command == "CoopFramesHave" || Command == "CoopFramesWanted")
	{
		if (Slot != class'CoopRole'.default.AssignedSlot || Slot <= 0)
		{
			return;
		}
		if (Command == "CoopFramesHave")
		{
			FramesHave(Seq);
		}
		else
		{
			FramesWanted(Seq);
		}
		return;
	}
	if (class'CoopRole'.default.AssignedSlot > 0 || class'CoopRole'.static.IsGuest())
	{
		return;
	}
	if (Command == "CoopRejoined")
	{
		class'CoopQuietLink'.static.HostCaughtUp(Slot, Seq);
		return;
	}
	Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	End = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	bResend = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) != 0;
	if (!class'CoopRole'.static.LiveGuest(Slot))
	{
		`log("ledger: seq" @ Seq @ "(" $ Kind $ ") of player" @ Slot @ "ignored: its connection is not live",, 'CoopLedger');
		return;
	}
	if (Kind == KIND_FRAMES)
	{
		TakeFrames(Slot, Seq, End, bResend);
		return;
	}
	default.PendingSlot = Slot;
	default.PendingSeq = Seq;
	default.PendingCommand = Kind;
}
