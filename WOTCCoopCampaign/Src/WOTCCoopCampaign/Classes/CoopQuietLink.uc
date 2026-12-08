//---------------------------------------------------------------------------------------
//  FILE:    CoopQuietLink.uc
//  PURPOSE: In a mission, a guest's link that fails one way comes back within seconds, with no screen, toast or map
//           load on either game, and nothing the guest sent lost or applied twice (CoopLedger).
//           Why: the guest's XCom channel to the host can stop for good while the host's sends still arrive (live game
//           2026-12-05: the guest's presence arrived, its feed entry and frames never; the engine's control channel still
//           carried its close). The engine side of the cause is open: the guest's engine stops sending, or the host's
//           engine acks a packet and drops the rest. The only way to a new channel is a new connection.
//           Detection (guest): in a running mission both sides beat every PulseSeconds (CoopHeartbeat.Send), and the
//           host's beat names the last beat it heard from each guest. A beat of this game the host has not reported for
//           QuickDeafSeconds, while the host's beats come at most HostGapSeconds apart, means this game's sends are lost
//           on the way (HostBeat). Phases of either game, a whole-history transfer and paced frames the host still reads
//           hold the count (WaitReason, TransferHold): their beats wait behind data the host does read. The host shows
//           it reads them by its answers to their marks and by its beat's count of this game's history pieces its
//           engine took in (TickPieces): over a slow link a batch takes longer than QuickDeafSeconds to answer. While
//           the host holds part of a history of this game and took some of it in, the count waits up to DeafSeconds
//           from the last piece: at 1 % loss and 60 +- 40 ms of lag the engine's send window fills and its first
//           unacked bunch stops it for seconds (lag60 run 20261208-140253).
//           Quiet rejoin (guest): the connection goes and a new one comes, with the same nonce and slot (Teardown). The
//           map stays loaded; CoopLink's "host left" screen, its toast and its trip to the main menu do not run
//           (CoopJoin.OnConnectionClosed, CoopLink.GuestJoined). The hello says the rejoin is quiet. Back in, the guest
//           sends its ledger again. No answer in RejoinGiveUpSeconds: it leaves the host-left way (GiveUp).
//           Hold (host): a guest's connection that closes in a running mission after HoldMinUnheard to HoldMaxUnheard
//           seconds without a beat is a quiet rejoin under way (HoldClose). Its slot stays connected: no roll call, drop
//           wait, toast or take-over, the token and its soldiers stay with the player, and the other guests' transfers
//           do not wait for it (LinkedSlots). A quiet hello of the slot ends the hold (HostRejoin); history the guest
//           missed meanwhile goes out once its ledger is in (HostCaughtUp). A hold with no hello for HoldSeconds ends
//           the normal way (CoopRole.LeaveClosed).
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopQuietLink extends Object config(CoopCampaign);

const STALL_MARK = -777;      // test: ConnectionInfo.CurrentSyncPointHistoryIndex of a connection whose guest data the heap check DLL drops
const MAX_SENT = 256;         // guest: beats kept while the host has not reported them

var config float PulseSeconds;         // in a running mission, a beat this often on both sides
var config float QuickDeafSeconds;     // guest: a beat the host has not reported this long, while its beats arrive: one way
var config float HostGapSeconds;       // guest: a host beat this long after the one before restarts the count
var config float RejoinGiveUpSeconds;  // guest: a quiet rejoin with no slot by then leaves the host-left way
var config float HoldMinUnheard;       // host: a close of a guest unheard for this long ...
var config float HoldMaxUnheard;       // ... up to this long is held for a quiet rejoin
var config float HoldSeconds;          // host: a held slot with no quiet hello by then leaves the normal way

// runtime state (config only so the defaults may be written)
var config float PulseAt;
var config bool bTestInMission;        // script tests: a running mission
var config bool bTestClock;            // script tests: Now() is TestNow
var config float TestNow;
// guest
var config array<int> SentNumbers;     // its beats the host has not reported, oldest first, and when each left
var config array<float> SentTimes;
var config float HostBeatAt;           // the host's last beat
var config float CountFrom;            // the count of a one-way loss starts no earlier than this
var config float MarkAnswerAt;         // the host's last answer to a history mark of this game
var config int HostPieces;             // the host's count of this game's history pieces in its last beat
var config float PieceAt;              // when that count last changed
var config int HostWaiting;            // the pieces of this game the host's last beat reports waiting for the rest of a history
var config string WaitWhy;             // why the count waits, as last logged
var config bool bQuiet;                // a quiet rejoin runs
var config bool bTeardownDue;          // its connection goes at the next fast tick
var config bool bForceDue;             // its connection attempt goes out at the next fast tick
var config float QuietAt;              // when the loss was found
var config float DetectAge;            // how long the oldest unreported beat had waited then
// host
var config array<int> HeardSlots;      // each guest's last beat
var config array<float> HeardTimes;
var config array<int> HeldSlots;       // slots held for a quiet rejoin, and since when
var config array<float> HeldAt;
var config array<int> BackSlots;       // slots back from a quiet rejoin whose "CoopRejoined" has not come yet
var config array<int> PieceSlots;      // each guest's history pieces the engine took in, a running count ...
var config array<int> PieceTotals;
var config array<int> PieceWaiting;    // ... and its pieces waiting in InGameData at the last fast tick
var config int StallSlot;              // test (@stalllink): the guest whose sends the DLL drops (0 = none)
var config int StallAtGrant;           // test (@stalllink SLOT grant): cut that guest's link at its next grant
var config bool bStallLogged;
var config bool bTestAckRejoin;        // test (@holdack N rejoin): the held ack goes down with the guest's link

static function float Now()
{
	return default.bTestClock ? default.TestNow : class'CoopLink'.static.Now();
}

// A running mission with a co-op partner: a guest with its slot on the mission map, or the host once unit actions began.
static function bool InMission()
{
	if (default.bTestInMission)
	{
		return true;
	}
	if (!class'CoopSession'.static.InTactical() || !class'CoopRole'.static.CoopActive() || CoopTacticalRuleset(`TACTICALRULES) == none)
	{
		return false;
	}
	return class'CoopRole'.default.AssignedSlot > 0 || class'CoopLink'.default.bMissionRunning;
}

// Guest: a quiet rejoin runs, from the loss found to the host's slot.
static function bool Rejoining()
{
	return default.bQuiet;
}

static function bool Pulsing()
{
	return InMission() && class'CoopHeartbeat'.static.HasPartners() && !default.bQuiet
		&& !class'CoopLink'.default.bReconnecting && !class'CoopLink'.default.bTearDownPending;
}

// CoopLink.FastTick
static function FastTick()
{
	local float T;

	T = Now();
	if (default.bTeardownDue)
	{
		Teardown();
		return;
	}
	if (default.bForceDue)
	{
		default.bForceDue = false;
		if (class'CoopLink'.default.bForcePending)
		{
			class'CoopLink'.default.bForcePending = false;
			`XCOMNETMANAGER.ForceConnectionAttempt();
			class'CoopLink'.default.AttemptAt = Max(1, class'CoopDropWait'.static.Clock());
		}
		return;
	}
	if (default.bQuiet && T - default.QuietAt > default.RejoinGiveUpSeconds)
	{
		GiveUp(T);
		return;
	}
	if (class'CoopRole'.static.IsGuest())
	{
		DropHeadless();
	}
	TickHolds(T);
	TickPieces();
	if (default.StallSlot > 0)
	{
		MarkStall();
	}
	if (Pulsing() && (T - default.PulseAt >= default.PulseSeconds || T < default.PulseAt))
	{
		default.PulseAt = T;
		class'CoopHeartbeat'.static.Send();
	}
}

// ---------------------------------------------------------------- guest

// CoopHeartbeat.Send, guest: beat Number left now.
static function BeatSent(int Number)
{
	if (class'CoopRole'.default.AssignedSlot <= 0)
	{
		return;
	}
	if (default.SentNumbers.Length >= MAX_SENT)
	{
		default.SentNumbers.Remove(1, 1);
		default.SentTimes.Remove(1, 1);
	}
	default.SentNumbers.AddItem(Number);
	default.SentTimes.AddItem(Now());
}

// CoopTacticalNet, guest: the host answered a history mark of this game: it reads what this game sends.
static function MarkAnswered()
{
	default.MarkAnswerAt = Now();
}

// CoopHeartbeat.Heard, guest: a beat of the host came, which reports this game's beat Last (-1: none), the count of
// this game's history pieces the host's engine took in (Pieces; -1: none) and those of them that wait for the rest of
// their history (Waiting; -1: none).
static function HostBeat(int Last, optional int Pieces = -1, optional int Waiting = -1)
{
	local float T, Gap, Age;
	local string Why;

	T = Now();
	Gap = default.HostBeatAt > 0 ? T - default.HostBeatAt : 0.0;
	default.HostBeatAt = T;
	while (Last >= 0 && default.SentNumbers.Length > 0 && default.SentNumbers[0] <= Last)
	{
		default.SentNumbers.Remove(0, 1);
		default.SentTimes.Remove(0, 1);
	}
	if (Pieces >= 0 && Pieces != default.HostPieces)
	{
		default.HostPieces = Pieces;
		default.PieceAt = T;
	}
	if (Waiting >= 0)
	{
		default.HostWaiting = Waiting;
	}
	Why = WaitReason(Last, Gap);
	if (Why != "")
	{
		LogWait(Why, T);
		default.CountFrom = T;
		return;
	}
	// a transfer the host reads holds the count, which runs on behind it: once the host stops reading it, a beat that
	// waited that long is late already
	Why = TransferHold(T);
	if (Why != "")
	{
		LogWait(Why, T);
		return;
	}
	default.WaitWhy = "";
	if (default.SentNumbers.Length == 0)
	{
		return;
	}
	Age = FMin(T - default.SentTimes[0], T - default.CountFrom);
	if (Age < default.QuickDeafSeconds)
	{
		return;
	}
	Begin(Age, Last);
}

// Once per reason, and only for a beat the host has missed long enough: a wait that hides a lost link shows.
static function LogWait(string Why, float T)
{
	if (Why != default.WaitWhy && default.SentTimes.Length > 0 && T - default.SentTimes[0] >= default.QuickDeafSeconds)
	{
		default.WaitWhy = Why;
		`log("quiet link: the host has not heard beat" @ default.SentNumbers[0] @ "of this game for" @ (T - default.SentTimes[0])
			@ "s; the count waits:" @ Why $ "; the host took in" @ default.HostPieces @ "history pieces of this game,"
			@ (T - default.PieceAt) @ "s ago the last",, 'CoopQuietLink');
	}
}

// HostBeat: why the count of a one-way loss starts again ("" = it runs).
static function string WaitReason(int Last, float Gap)
{
	if (!InMission())
	{
		return "no running mission";
	}
	if (Last < 0)
	{
		return "the host does not report this game";
	}
	if (Gap < 0 || Gap > default.HostGapSeconds)
	{
		return "the host's beat came" @ Gap @ "s after the one before";
	}
	if (default.bQuiet || class'CoopLink'.default.bReconnecting || class'CoopLink'.default.bTearDownPending)
	{
		return "the connection is being made again";
	}
	if (class'CoopHeartbeat'.default.MyPhase != class'CoopHeartbeat'.const.PHASE_NONE || class'CoopHeartbeat'.static.Covered())
	{
		return "a phase of this game runs";
	}
	if (class'CoopHeartbeat'.static.Busy(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
	{
		return "a phase of the host's game runs";
	}
	return "";
}

// HostBeat: a transfer of this game that holds its beats behind data the host reads ("" = none). The host reads it
// while it answers its marks or its count of this game's pieces grows. A host that holds part of a history of this
// game, after it took some of this transfer in, waits for the rest of it: a filled send window drains in seconds.
static function string TransferHold(float T)
{
	local float Read;

	if (!class'CoopHistoryPacer'.static.Active())
	{
		return "";
	}
	Read = FMax(FMax(default.MarkAnswerAt, class'CoopHistoryPacer'.default.TransferStart), default.PieceAt);
	if (T - Read < default.QuickDeafSeconds)
	{
		return class'CoopHistoryPacer'.default.bFrames ? "this game's paced frames hold its beats"
			: "this game's history transfer holds its beats";
	}
	if (default.HostWaiting > 0 && Read > class'CoopHistoryPacer'.default.TransferStart
		&& T - Read < class'CoopHeartbeat'.default.DeafSeconds)
	{
		return "the host holds part of this game's history and waits for the rest";
	}
	// a batch of a whole history fills the channel ahead of the beats for seconds
	if (!class'CoopHistoryPacer'.default.bFrames
		&& class'CoopHistoryPacer'.static.SinceProgress() < class'CoopHeartbeat'.default.DeafSeconds)
	{
		return "this game's history transfer holds its beats";
	}
	return "";
}

static function Begin(float Age, int Last)
{
	`log("quiet link: the host has not heard beat" @ default.SentNumbers[0] @ "of this game for" @ Age
		@ "s while its own beats arrive (last heard" @ Last $ "): the link is lost one way; reconnecting quietly as player"
		@ class'CoopRole'.default.AssignedSlot,, 'CoopQuietLink');
	default.bQuiet = true;
	default.QuietAt = Now();
	default.DetectAge = Age;
	default.bTeardownDue = true;
	class'CoopLink'.default.bReconnecting = true;
	class'CoopLink'.default.JoinedAt = 0;
	class'CoopLink'.default.WantSlot = class'CoopRole'.default.AssignedSlot;
	class'CoopLinkTimer'.static.Ensure();
}

// The connection goes, outside the network callback, and a new one starts. Pieces of a history the host was sending on
// it never complete: they leave the queue, or the next history would land in their buffer. The history base both games
// hold stays: the host's next partial history is built on it.
static function Teardown()
{
	local XComGameStateNetworkManager NetMgr;
	local array<byte> Base;
	local int Removed, i;

	default.bTeardownDue = false;
	NetMgr = `XCOMNETMANAGER;
	for (i = NetMgr.InGameData.Length - 1; i >= 0; i--)
	{
		if (NetMgr.InGameData[i].GameDataType == eGDT_History || NetMgr.InGameData[i].GameDataType == eGDT_HistoryDelta)
		{
			NetMgr.InGameData.Remove(i, 1);
			Removed++;
		}
	}
	Base = NetMgr.BaseHistoryData;
	NetMgr.Disconnect();
	NetMgr.ResetConnectionData();
	if (NetMgr.BaseHistoryData.Length == 0 && Base.Length > 0)
	{
		NetMgr.BaseHistoryData = Base;
	}
	`log("quiet link: left the connection to the host (" $ Removed @ "pieces of a history on their way dropped);"
		@ "this game stays on the map and connects again",, 'CoopQuietLink');
	class'CoopLink'.static.TryConnect();
	default.bForceDue = true;
}

// CoopJoin, guest: the old connection closed during a quiet rejoin. The slot stays this game's.
static function GuestClosed()
{
	class'CoopHeartbeat'.static.Forget(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	`log("quiet link: the old connection to the host closed; this game keeps player slot"
		@ class'CoopRole'.default.AssignedSlot,, 'CoopQuietLink');
}

// CoopLink.GuestJoined: the host gave this game its slot. True when that ends a quiet rejoin: no toast, no loading screen;
// the ledger goes out again.
static function bool Rejoined(int Slot)
{
	local float T;

	if (!default.bQuiet)
	{
		return false;
	}
	T = Now();
	default.bQuiet = false;
	default.bForceDue = false;
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.JoinedAt = 0;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.WantSlot = Slot;
	class'CoopLink'.default.bHistorySinceJoin = true;
	class'CoopTacticalNet'.default.bWholeDue = false;
	default.SentNumbers.Length = 0;
	default.SentTimes.Length = 0;
	default.HostBeatAt = 0;
	default.CountFrom = T;
	default.WaitWhy = "";
	class'CoopHeartbeat'.static.HostJoined();
	`log("quiet link: back as player" @ Slot @ (T - default.QuietAt) @ "s after the link was found lost one way (found after"
		@ default.DetectAge @ "s)",, 'CoopQuietLink');
	if (class'CoopLink'.default.bGuestSteam)
	{
		class'CoopSteamJoin'.static.GuestSendSteamId(Slot);
	}
	class'CoopLedger'.static.Resend();
	return true;
}

// No slot RejoinGiveUpSeconds after the loss: this game leaves the connection as for a host that is gone, behind the
// "host left" screen (CoopLink.GuestLostHost).
static function GiveUp(float T)
{
	local int Slot;

	`log("quiet link: no answer from the host" @ (T - default.QuietAt) @ "s after the quiet rejoin began:"
		@ "this game leaves the connection as for a lost host",, 'CoopQuietLink');
	default.bQuiet = false;
	default.bForceDue = false;
	default.bTeardownDue = false;
	Slot = class'CoopRole'.default.AssignedSlot;
	class'CoopLink'.default.DropHow = class'CoopMissionLoading'.const.LEFT_HERE;
	class'CoopLink'.default.DropReason = class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		@ class'CoopHeartbeat'.const.DEAF_REASON;
	if (`XCOMNETMANAGER.HasClientConnection())
	{
		class'CoopLink'.static.DropHost(class'CoopLink'.default.DropHow, class'CoopLink'.default.DropReason);
		return;
	}
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopLink'.static.GuestLostHost(Slot);
}

// ---------------------------------------------------------------- host

// CoopHeartbeat.Heard, host: a beat of guest Slot came.
static function HostHeard(int Slot)
{
	local int i;

	i = default.HeardSlots.Find(Slot);
	if (i == INDEX_NONE)
	{
		default.HeardSlots.AddItem(Slot);
		default.HeardTimes.AddItem(Now());
		return;
	}
	default.HeardTimes[i] = Now();
}

static function float HeardTime(int Slot)
{
	local int i;

	i = default.HeardSlots.Find(Slot);
	return i != INDEX_NONE ? default.HeardTimes[i] : -1000.0;
}

// Host, each fast tick in a mission: the history pieces of each connected guest waiting in InGameData (taken in by the
// engine, not yet a whole history). A rise adds to the guest's running count, which the host's beat reports
// (CoopHeartbeat.HeardText): a guest whose beats wait behind its pieces sees that the host reads them.
static function TickPieces()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> ByConnection;
	local int i, Conn, Slot, Waiting;

	if (class'CoopHeartbeat'.static.OnGuest() || class'CoopRole'.default.ConnectedSlots.Length == 0 || !InMission())
	{
		return;
	}
	NetMgr = `XCOMNETMANAGER;
	ByConnection.Length = NetMgr.Connections.Length;
	for (i = 0; i < NetMgr.InGameData.Length; i++)
	{
		Conn = NetMgr.InGameData[i].ConnectionIndex;
		if (Conn >= 0 && Conn < ByConnection.Length)
		{
			ByConnection[Conn] = ByConnection[Conn] + 1;
		}
	}
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		Waiting = 0;
		for (Conn = 0; Conn < ByConnection.Length; Conn++)
		{
			if (ByConnection[Conn] > 0 && class'CoopJoin'.static.ConnectionSlot(Conn) == Slot)
			{
				Waiting += ByConnection[Conn];
			}
		}
		PiecesWaiting(Slot, Waiting);
	}
}

// Host: Waiting history pieces of guest Slot wait in InGameData now. A rise adds to the slot's running count.
static function PiecesWaiting(int Slot, int Waiting)
{
	local int i;

	i = default.PieceSlots.Find(Slot);
	if (i == INDEX_NONE)
	{
		i = default.PieceSlots.Length;
		default.PieceSlots.AddItem(Slot);
		default.PieceTotals.AddItem(0);
		default.PieceWaiting.AddItem(0);
	}
	if (Waiting > default.PieceWaiting[i])
	{
		default.PieceTotals[i] = default.PieceTotals[i] + Waiting - default.PieceWaiting[i];
	}
	default.PieceWaiting[i] = Waiting;
}

// Host: the history pieces of guest Slot the engine took in, as counted at the fast ticks.
static function int PiecesOf(int Slot)
{
	local int i;

	i = default.PieceSlots.Find(Slot);
	return i != INDEX_NONE ? default.PieceTotals[i] : 0;
}

// Host: the history pieces of guest Slot that wait in InGameData for the rest of their history, at the last fast tick.
static function int PiecesWaitingOf(int Slot)
{
	local int i;

	i = default.PieceSlots.Find(Slot);
	return i != INDEX_NONE ? default.PieceWaiting[i] : 0;
}

static function bool Held(int Slot)
{
	return default.HeldSlots.Find(Slot) != INDEX_NONE;
}

// The guest slots with a connection: the connected ones but those held for a quiet rejoin (CoopHistoryPacer.Peers).
static function array<int> LinkedSlots()
{
	local array<int> Slots;
	local int Slot;

	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (!Held(Slot))
		{
			Slots.AddItem(Slot);
		}
	}
	return Slots;
}

// CoopRole.ConnectionClosed, host: the connection at ConnectionIdx of guest Slot closed. True when it is held for a quiet
// rejoin, or was the old connection of a guest whose new one is live: no roll call.
static function bool HoldClose(int ConnectionIdx, int Slot)
{
	local float Unheard;

	if (Slot <= 0)
	{
		return false;
	}
	if (NewLinkLive(ConnectionIdx, Slot))
	{
		`log("quiet link: an old connection of player" @ Slot @ "closed; its new connection is live",, 'CoopQuietLink');
		return true;
	}
	if (Held(Slot))
	{
		return true;
	}
	if (!MayHold(Slot))
	{
		return false;
	}
	Unheard = Now() - HeardTime(Slot);
	if (!UnheardFits(Slot))
	{
		`log("quiet link: player" @ Slot $ "'s connection closed" @ Unheard @ "s after its last beat: no quiet rejoin;"
			@ "it leaves the normal way",, 'CoopQuietLink');
		return false;
	}
	default.HeldSlots.AddItem(Slot);
	default.HeldAt.AddItem(Now());
	if (default.StallSlot == Slot)
	{
		default.StallSlot = 0;
	}
	if (class'CoopSharedTurn'.default.Holder == Slot)
	{
		DropGuestPieces(Slot);
	}
	`log("quiet link: player" @ Slot $ "'s connection closed" @ Unheard @ "s after its last beat in a running mission:"
		@ "its slot, soldiers and turn wait up to" @ default.HoldSeconds @ "s for it to come back",, 'CoopQuietLink');
	return true;
}

// Host (CoopRoster.OnConnectionClosed): HoldClose is true for this close. The two close delegates run in either order,
// so this asks the same questions without the hold's effects.
static function bool KeepsLink(int ConnectionIdx, int Slot)
{
	return Slot > 0 && (NewLinkLive(ConnectionIdx, Slot) || Held(Slot) || (MayHold(Slot) && UnheardFits(Slot)));
}

// Host: another connection than ConnectionIdx belongs to guest Slot.
static function bool NewLinkLive(int ConnectionIdx, int Slot)
{
	local int i;

	for (i = 0; i < `XCOMNETMANAGER.Connections.Length; i++)
	{
		if (i != ConnectionIdx && class'CoopJoin'.static.ConnectionSlot(i) == Slot)
		{
			return true;
		}
	}
	return false;
}

// Host: guest Slot is a live player of a running mission, so a close of its connection may be held.
static function bool MayHold(int Slot)
{
	return InMission() && class'CoopRole'.default.ConnectedSlots.Find(Slot) != INDEX_NONE
		&& class'CoopRole'.default.ClosedSlots.Find(Slot) == INDEX_NONE;
}

// Host: guest Slot's last beat is recent enough, and old enough, for a quiet rejoin.
static function bool UnheardFits(int Slot)
{
	local float Unheard;

	Unheard = Now() - HeardTime(Slot);
	return Unheard >= default.HoldMinUnheard && Unheard <= default.HoldMaxUnheard;
}

// Guest, each fast tick: history pieces that lack the first piece of their item came on the new connection after a
// quiet rejoin. They are the rest of a history the host kept sending to the other guests (CoopHistoryPacer.KeepGoing);
// its first part went with the old connection (Teardown). They never complete, and the engine puts a history together
// only from the first item in InGameData, so every history behind them would wait for good. The whole history comes
// after them (HostCaughtUp).
static function DropHeadless()
{
	local XComGameStateNetworkManager NetMgr;
	local int Index, Removed;

	NetMgr = `XCOMNETMANAGER;
	if (NetMgr.InGameData.Length == 0 || NetMgr.InGameData[0].BunchOffset == 0)
	{
		return;
	}
	Index = NetMgr.InGameData[0].HistoryIndex;
	for (Removed = 0; Removed < NetMgr.InGameData.Length; Removed++)
	{
		if (NetMgr.InGameData[Removed].HistoryIndex != Index || (Removed > 0 && NetMgr.InGameData[Removed].BunchOffset == 0)
			|| (NetMgr.InGameData[Removed].GameDataType != eGDT_History && NetMgr.InGameData[Removed].GameDataType != eGDT_HistoryDelta))
		{
			break;
		}
	}
	if (Removed == 0)
	{
		return;
	}
	NetMgr.InGameData.Remove(0, Removed);
	`log("quiet link: dropped" @ Removed @ "pieces of history" @ Index @ "whose start went with the old connection;"
		@ "the whole history comes after them",, 'CoopQuietLink');
}

// Host: the token holder's turn frames that were on their way when its connection closed never complete. Their pieces
// leave the queue, or the frames it sends again would land in their buffer (CoopHistoryPacer's header).
static function DropGuestPieces(int Slot)
{
	local XComGameStateNetworkManager NetMgr;
	local int Removed, i;

	NetMgr = `XCOMNETMANAGER;
	for (i = NetMgr.InGameData.Length - 1; i >= 0; i--)
	{
		if (NetMgr.InGameData[i].GameDataType == eGDT_History || NetMgr.InGameData[i].GameDataType == eGDT_HistoryDelta)
		{
			NetMgr.InGameData.Remove(i, 1);
			Removed++;
		}
	}
	if (Removed > 0)
	{
		`log("quiet link: dropped" @ Removed @ "pieces of player" @ Slot $ "'s frames that were on their way",, 'CoopQuietLink');
	}
}

// Host, each fast tick: a hold with no quiet hello for HoldSeconds ends the normal way.
static function TickHolds(float T)
{
	local int Slot, i;

	for (i = default.HeldSlots.Length - 1; i >= 0; i--)
	{
		if (T - default.HeldAt[i] < default.HoldSeconds && T >= default.HeldAt[i])
		{
			continue;
		}
		Slot = default.HeldSlots[i];
		default.HeldSlots.Remove(i, 1);
		default.HeldAt.Remove(i, 1);
		`log("quiet link: player" @ Slot @ "did not come back in" @ default.HoldSeconds @ "s: it leaves the normal way",, 'CoopQuietLink');
		class'CoopLedger'.static.Thaw(Slot);
		class'CoopRole'.static.LeaveClosed(Slot);
	}
}

// CoopJoin.AnswerHello, host: a quiet hello of guest Slot, whose game still holds the slot. Its hold ends; the slot's
// silence counts from now. A guest whose beats this game still heard as its old connection closed got no hold: the
// roll call that close started counts it as present, or the roll call's end would drop it (lag60 run
// 20261208-140253: the slot left 5 s after the quiet hello, and the guest's map loaded again). A transfer under way
// keeps going for the other guests (CoopHistoryPacer.KeepGoing).
static function HostRejoin(int Slot)
{
	local int i;

	i = default.HeldSlots.Find(Slot);
	if (i != INDEX_NONE)
	{
		`log("quiet link: player" @ Slot @ "is back after" @ (Now() - default.HeldAt[i]) @ "s on hold;"
			@ "its slot, soldiers and turn stayed with it",, 'CoopQuietLink');
		default.HeldSlots.Remove(i, 1);
		default.HeldAt.Remove(i, 1);
	}
	else if (class'CoopRole'.default.ClosedSlots.Find(Slot) != INDEX_NONE)
	{
		`log("quiet link: player" @ Slot @ "came back quietly while the roll call for its closed connection runs:"
			@ "it counts as present",, 'CoopQuietLink');
	}
	else
	{
		`log("quiet link: player" @ Slot @ "came back quietly before its old connection closed here",, 'CoopQuietLink');
	}
	if (default.BackSlots.Find(Slot) == INDEX_NONE)
	{
		default.BackSlots.AddItem(Slot);
	}
	if (default.StallSlot == Slot)
	{
		default.StallSlot = 0;
	}
	class'CoopRole'.default.ClosedSlots.RemoveItem(Slot);
	class'CoopRole'.static.MarkPresent(Slot);
	class'CoopHeartbeat'.static.Reset(Slot);
	HostHeard(Slot);
	class'CoopLedger'.static.Thaw(Slot);
	class'CoopHistoryPacer'.static.KeepGoing(Slot, "is back on a new connection");
}

// "CoopRejoined"(slot, frames), host: the guest's ledger is in. A guest that holds fewer frames than this game, or whose
// answer to a history this game sent while it was away is missing, gets the whole history in place of what it missed.
static function HostCaughtUp(int Slot, int GuestFrames)
{
	local int Frames;

	if (default.BackSlots.Find(Slot) == INDEX_NONE)
	{
		return;
	}
	default.BackSlots.RemoveItem(Slot);
	Frames = `XCOMHISTORY.GetNumGameStates();
	if (Frames <= GuestFrames && class'CoopSharedTurn'.default.SyncAckSlots.Find(Slot) == INDEX_NONE
		&& class'CoopTacticalNet'.default.RelayAckSlots.Find(Slot) == INDEX_NONE)
	{
		`log("quiet link: player" @ Slot @ "holds every frame of this game (" $ Frames $ "): no history goes out",, 'CoopQuietLink');
		return;
	}
	`log("quiet link: player" @ Slot @ "holds" @ GuestFrames @ "frames, this game" @ Frames $ ": the whole history goes out"
		@ "in place of what it missed",, 'CoopQuietLink');
	if (class'CoopTactical'.static.SharedTurns())
	{
		if (class'CoopSharedTurn'.default.SyncAckSlots.Find(Slot) == INDEX_NONE)
		{
			class'CoopSharedTurn'.default.SyncAckSlots.AddItem(Slot);
		}
		class'CoopTacticalNet'.static.Announce("shared");
		return;
	}
	if (class'CoopTacticalNet'.default.RelayAckSlots.Find(Slot) == INDEX_NONE)
	{
		class'CoopTacticalNet'.default.RelayAckSlots.AddItem(Slot);
	}
	class'CoopTacticalNet'.static.Announce("relay");
}

// ---------------------------------------------------------------- test hooks

// "@stalllink SLOT [grant]", host: what player SLOT sends is dropped from now, or from its next grant on, while its
// packets are still acked (the heap check DLL with COOPHOOK_STALL=1, Scenario.stall_link).
static function StallLink(string Args)
{
	local array<string> Parts;
	local int Slot;

	Parts = SplitString(Args, " ", true);
	Slot = Parts.Length > 0 ? int(Parts[0]) : 1;
	if (Parts.Length > 1 && Parts[1] ~= "grant")
	{
		default.StallAtGrant = Slot;
		`log("test: the link of player" @ Slot @ "is cut one way at its next grant",, 'CoopQuietLink');
		return;
	}
	CutLink(Slot);
}

static function CutLink(int Slot)
{
	default.StallSlot = Slot;
	default.bStallLogged = false;
	MarkStall();
}

// CoopSharedTurn.SendGrant, host: the grant to Slot went out.
static function Granted(int Slot)
{
	if (default.StallAtGrant > 0 && Slot == default.StallAtGrant)
	{
		default.StallAtGrant = 0;
		CutLink(Slot);
	}
}

// "@holdack SECONDS [rejoin]", host: the next partial history's ack waits SECONDS (CoopTacticalNet.TestAckHoldSeconds).
// With "rejoin" it never goes out: the echo of every guest stays where it is now (CoopLedger.FreezeEchoes), and the
// link of the guest that sent the history is cut one way as it comes in (AckLostWithLink).
static function HoldAck(string Args)
{
	local array<string> Parts;

	Parts = SplitString(Args, " ", true);
	class'CoopTacticalNet'.default.TestAckHoldSeconds = Parts.Length > 0 ? int(Parts[0]) : 6;
	if (Parts.Length > 1 && Parts[1] ~= "rejoin")
	{
		default.bTestAckRejoin = true;
		class'CoopLedger'.static.FreezeEchoes();
	}
}

// CoopTacticalNet, host: a partial history whose ack a test holds (@holdack N rejoin) is in. The ack goes down with the
// link of the player that sent it, which is cut now. True when the ack is not to go out at all.
static function bool AckLostWithLink()
{
	local int Slot;

	if (!default.bTestAckRejoin)
	{
		return false;
	}
	default.bTestAckRejoin = false;
	Slot = class'CoopSharedTurn'.default.Holder;
	if (Slot <= 0 && class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		Slot = class'CoopRole'.default.ConnectedSlots[0];
	}
	`log("test: the ack of player" @ Slot $ "'s partial history goes down with its link (holdack rejoin)",, 'CoopQuietLink');
	CutLink(Slot);
	return true;
}

// The test's mark on the connection of StallSlot, written again each fast tick until it closes. Only the slot's oldest
// connection: the engine appends a new one at the end of its list, and the guest's quiet rejoin comes on that one.
static function MarkStall()
{
	local XComGameStateNetworkManager NetMgr;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = 0; i < NetMgr.Connections.Length; i++)
	{
		if (class'CoopJoin'.static.ConnectionSlot(i) == default.StallSlot)
		{
			NetMgr.Connections[i].CurrentSyncPointHistoryIndex = STALL_MARK;
			if (!default.bStallLogged)
			{
				default.bStallLogged = true;
				`log("test: the link of player" @ default.StallSlot @ "is cut one way from here: what it sends on connection" @ i
					@ "is dropped",, 'CoopQuietLink');
			}
			return;
		}
	}
}
