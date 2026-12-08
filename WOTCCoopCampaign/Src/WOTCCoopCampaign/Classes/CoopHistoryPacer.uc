//---------------------------------------------------------------------------------------
//  FILE:    CoopHistoryPacer.uc
//  PURPOSE: Hands a large outgoing history to the network manager in batches the connection can take.
//
//           Why: the engine queues a history as pieces of 608 bytes (SendHistory and QueueData in XCom2.exe,
//           +0xe01700 and +0xdc4990: 704-byte pieces with a 96-byte header) in
//           XComGameStateNetworkManager.OutGameData. TickOutData (+0xe05fa0) hands every queued piece to each
//           connection's XCom channel in a single frame. That channel sends while fewer than 127 reliable
//           pieces wait for an ack and queues the rest, at most 1024 (UFxsChannel SendBunch +0x9b6ad0,
//           QueueMessage +0x9b4a60). TickOutData stops once that queue holds 1023, but its stop path still
//           removes the piece it did not send (+0xe0611c to +0xe06122), and one more in every frame the queue
//           stays full. The receiver keeps pieces only in order (ReceiveData +0xdf8e20, "Found Out of Order
//           Data ... removing this data!") and applies a history only once all its pieces are in (TickInData
//           +0xe05c40). So a history of more than about 1,148 pieces (680 KB), queued at once, never arrives.
//
//           How: while a transfer runs, OutGameData holds one batch of BATCH_PIECES pieces at a time; the rest,
//           and anything queued after it, waits here in order. Once TickOutData has handed a batch to the
//           channel, the command "CoopHistoryMark" follows it on the same reliable, ordered channel; a peer
//           answers "CoopHistoryMarkAck" when the mark arrives, so after every piece of the batch. The next
//           batch goes out once every peer answered. The receiver still gets the engine's own pieces.
//
//           The receiver's engine puts an item together from every piece it holds with the item's HistoryIndex
//           (TickInData: it sums the pieces of the first item's index up to that item's piece count, then copies
//           every piece of that index into one buffer at the piece's BunchOffset and removes it), and every whole
//           history has HistoryIndex -2 (SendHistory, QueueData call at +0xe01922). Pieces of a second whole
//           history that arrive before the first is applied go into the first one's buffer, past its end when the
//           second is larger, and are lost with it (run 20261207-070117-test_relay_rejoin: the relay of a guest's
//           frames, queued behind the join history, reached neither guest). So a batch ends before an item whose
//           HistoryIndex an item of that batch has (BatchPieces), and a whole history always goes out as a
//           transfer, so its mark holds back the next one until every peer has it.
//
//           Each frame the pacer ticks in the last actor tick group (TG_PostUpdateWork) and moves data queued
//           since its last tick behind a running transfer. A send made inside a network callback (a remote
//           command) can reach TickOutData before that tick, so senders in script call TakeOver right after
//           their send. One pacer per map (Ensure); the state is static.
//
//           Shared-turn frames (TakeOver(true): a guest's to the host, the host's to every guest) go out in batches
//           of STREAM_PIECES, so the channel always has room for the commands sent between them: a beat, a feed
//           entry, a presence. A batch of 512 fills the 127
//           pieces that may wait for an ack, and the rest queue in the channel ahead of every later command. Under
//           jitter that reorders acks the engine sends the first unacked piece again at each out-of-order ack and
//           ignores the late ack of its older packet, so that queue drained at about 30 pieces a second: in run
//           20261208-114822-test_shared_turn-v1tebohf (60 ms lag, 40 ms variance, 1% loss) Bob's 394 pieces queued
//           270 deep, and the host heard none of his beats for 11 s, though every piece arrived. The host's own
//           frames held its beats to Bob the same way: 11 to 15 s between two of them in run
//           20261208-121257-test_shared_link_stream-5374ecl_. A batch of the host goes to every guest, and the next one
//           waits for every guest's answer (Peers).
//---------------------------------------------------------------------------------------
class CoopHistoryPacer extends Actor config(CoopCampaign);

// 512 pieces enter the channel at once: 127 go out, 385 wait in its queue of 1024, far from full
const BATCH_PIECES = 512;
// shared-turn frames: a batch and its mark leave most of the 127 pieces that may wait for an ack to other commands
const STREAM_PIECES = 48;

// runtime state (config only so the default may be written)
var config bool bRunning;           // a transfer runs: until every peer answered the mark of its last batch
var config array<XComGameStateNetworkManager.PendingGameData> Held;    // pieces not handed to the engine yet, in order
var config int Mark;                // number of the newest batch released
var config bool bMarkDue;           // that batch's mark goes out once the engine has handed the batch to the channel
var config array<int> Awaiting;     // slots whose answer to the mark is missing (-1: any one peer)
var config int TransferPieces;      // pieces of the running transfer (stats for the log)
var config int TransferBatches;
var config int LaterPieces;         // pieces queued by others while the transfer ran
var config float TransferStart;
var config bool bFrames;            // the running transfer started with shared-turn frames: batches of STREAM_PIECES
var config int Released;            // pieces of the running transfer handed to the engine so far
var config int ProgressAt;          // CoopDropWait clock of the transfer's start or of the last answer to a mark

static function Ensure()
{
	local WorldInfo WI;
	local CoopHistoryPacer Pacer;

	WI = class'WorldInfo'.static.GetWorldInfo();
	foreach WI.AllActors(class'CoopHistoryPacer', Pacer)
	{
		return;
	}
	WI.Spawn(class'CoopHistoryPacer');
}

// Right after a send from script: what the engine cannot hand to the connection in one frame waits here.
// bTurnFrames: the send holds shared-turn frames, which go out in batches of STREAM_PIECES (the header).
static function TakeOver(optional bool bTurnFrames)
{
	Ensure();
	Meter(bTurnFrames);
}

event Tick(float DeltaTime)
{
	Meter();
}

static function bool Active()
{
	return default.bRunning;
}

// The pieces of Queue, from its start, that go out as one batch: at most Max, and none from an item on whose
// HistoryIndex an earlier item in the batch has pieces (the header: one HistoryIndex in flight at a time).
static function int BatchPieces(const out array<XComGameStateNetworkManager.PendingGameData> Queue, int Max)
{
	local array<int> Indices;
	local int i;

	for (i = 0; i < Queue.Length && i < Max; i++)
	{
		if (i > 0 && Queue[i].BunchOffset != 0)
		{
			continue;
		}
		if (Indices.Find(Queue[i].HistoryIndex) != INDEX_NONE)
		{
			break;
		}
		Indices.AddItem(Queue[i].HistoryIndex);
	}
	return i;
}

// A queue holds a whole history: it goes out as a transfer, however small (the header: its mark holds back the next)
static function bool HoldsWhole(const out array<XComGameStateNetworkManager.PendingGameData> Queue)
{
	return Queue.Find('GameDataType', eGDT_History) != INDEX_NONE;
}

static function Meter(optional bool bTurnFrames)
{
	local XComGameStateNetworkManager NetMgr;
	local array<byte> Params;
	local int First, i;

	NetMgr = `XCOMNETMANAGER;
	if (NetMgr.Connections.Length == 0)
	{
		// the engine drops its queue without a connection (TickOutData); so does this
		if (Active())
		{
			`log("history transfer dropped: no connection;" @ default.Held.Length @ "pieces held",, 'CoopHandoff');
			EndTransfer();
		}
		return;
	}
	if (!Active() && NetMgr.OutGameData.Length <= (bTurnFrames ? STREAM_PIECES : BATCH_PIECES) && !HoldsWhole(NetMgr.OutGameData))
	{
		return;
	}
	// released pieces lead the queue; everything after them waits behind the pieces held
	for (First = 0; First < NetMgr.OutGameData.Length && NetMgr.OutGameData[First].PendingState == ePDS_Sent; First++)
	{
	}
	if (Active())
	{
		default.LaterPieces += NetMgr.OutGameData.Length - First;
	}
	else
	{
		default.bRunning = true;
		default.bFrames = bTurnFrames;
		default.TransferPieces = NetMgr.OutGameData.Length;
		default.TransferBatches = 0;
		default.Released = 0;
		default.LaterPieces = 0;
		default.TransferStart = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
		default.ProgressAt = class'CoopDropWait'.static.Clock();
		`log("history transfer:" @ NetMgr.OutGameData.Length @ "pieces, in batches of" @ BatchSize(),, 'CoopHandoff');
	}
	for (i = First; i < NetMgr.OutGameData.Length; i++)
	{
		default.Held.AddItem(NetMgr.OutGameData[i]);
	}
	NetMgr.OutGameData.Remove(First, NetMgr.OutGameData.Length - First);

	// the released batch has left the queue (TickOutData handed it to the channel): its mark follows it
	if (default.bMarkDue && NetMgr.OutGameData.Length == 0)
	{
		default.bMarkDue = false;
		default.Awaiting = Peers();
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Mark, Params);
		// how far the transfer is, for the receiver's progress line (CoopStatusLine)
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Min(default.Released, default.TransferPieces), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.TransferPieces, Params);
		NetMgr.SendRemoteCommand("CoopHistoryMark", Params);
	}
	ForgetLeftPeers();
	if (default.bMarkDue || default.Awaiting.Length > 0)
	{
		return;
	}
	if (default.Held.Length == 0)
	{
		`log("history transfer done:" @ default.TransferPieces @ "pieces in" @ default.TransferBatches @ "batches,"
			@ (class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - default.TransferStart) @ "s;"
			@ default.LaterPieces @ "pieces queued meanwhile went after it",, 'CoopHandoff');
		EndTransfer();
		return;
	}
	Release(NetMgr);
}

static function Release(XComGameStateNetworkManager NetMgr)
{
	local XComGameStateNetworkManager.PendingGameData Piece;
	local int Count, i;

	Count = BatchPieces(default.Held, BatchSize());
	for (i = 0; i < Count; i++)
	{
		Piece = default.Held[i];
		Piece.PendingState = ePDS_Sent;    // tags the piece as released; TickOutData and SendData do not read this field
		NetMgr.OutGameData.AddItem(Piece);
	}
	default.Held.Remove(0, Count);
	default.Released += Count;
	default.Mark++;
	default.TransferBatches++;
	default.bMarkDue = true;
}

static function int BatchSize()
{
	return default.bFrames ? STREAM_PIECES : BATCH_PIECES;
}

// CoopHeartbeat.CheckDeaf: seconds since the running transfer started or a peer last answered one of its marks
static function int SinceProgress()
{
	return class'CoopDropWait'.static.Since(default.ProgressAt);
}

// The machines that answer a mark: the host for a guest; for the host, the guests with a slot and a connection (any
// one when none has a slot yet). A slot held for a quiet rejoin has no connection (CoopQuietLink.LinkedSlots).
static function array<int> Peers()
{
	local array<int> Slots;

	if (class'CoopRole'.static.IsGuest())
	{
		Slots.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		return Slots;
	}
	Slots = class'CoopQuietLink'.static.LinkedSlots();
	if (Slots.Length == 0)
	{
		Slots.AddItem(-1);
	}
	return Slots;
}

// Host: a guest that left, or whose slot waits for a quiet rejoin, will not answer.
static function ForgetLeftPeers()
{
	local array<int> Linked;
	local int i;

	if (class'CoopRole'.static.IsGuest())
	{
		return;
	}
	Linked = class'CoopQuietLink'.static.LinkedSlots();
	for (i = default.Awaiting.Length - 1; i >= 0; i--)
	{
		if (default.Awaiting[i] >= 0 && Linked.Find(default.Awaiting[i]) == INDEX_NONE)
		{
			default.Awaiting.Remove(i, 1);
		}
	}
}

// CoopTacticalNet: a peer received the mark AckMark.
static function OnMarkAck(int AckMark, int Slot)
{
	local int Idx;

	if (AckMark != default.Mark || default.Awaiting.Length == 0)
	{
		return;
	}
	Idx = default.Awaiting.Find(Slot);
	if (Idx == INDEX_NONE)
	{
		Idx = default.Awaiting.Find(-1);
	}
	if (Idx != INDEX_NONE)
	{
		default.Awaiting.Remove(Idx, 1);
		default.ProgressAt = class'CoopDropWait'.static.Clock();
	}
}

// Host: guest Slot's connection closed and waits for a quiet rejoin, or Slot came back on a new connection
// (CoopQuietLink.KeepsLink, HostRejoin). The other guests keep the transfer. Dropping it for every guest made them
// throw away what they held and wait for the whole history (run 20261208-143854-test_shared_link_stall_relay_transfer
// [cut]: Cat dropped 48 pieces of Ann's 89-piece move and got its frames from the 702-piece whole history that caught
// up Bob). Slot's answer to the mark in flight went with its old connection, so the transfer no longer waits for it. A
// new connection of Slot gets the rest of the history in flight: that game drops it (CoopQuietLink.DropHeadless) and
// gets the whole history after it (CoopQuietLink.HostCaughtUp). The engine sends every queued piece to every
// connection (TickOutData), and a guest's engine applies a partial history only on its own base, so Slot cannot get
// a smaller catch-up without the other guests.
static function KeepGoing(int Slot, string Why)
{
	if (!Active())
	{
		return;
	}
	default.Awaiting.RemoveItem(Slot);
	`log("history transfer keeps going for the other guests: player" @ Slot @ Why $ ";" @ default.Held.Length
		@ "pieces held," @ default.Released @ "of" @ default.TransferPieces @ "released",, 'CoopHandoff');
}

// Host (CoopRoster): a connection closed. The mark of the batch in flight went down with it, so its answer never
// comes; a guest that reconnects in the same frame keeps its slot, so ForgetLeftPeers keeps waiting for it as well.
// The transfer then waited for good, and every whole send after it queued up behind it (lategame_soak 2026-11-28: the
// guest's connection timed out during the 98 s post-mission movie and reconnected in the same frame; the next campaign
// send sat behind it, 39,562 pieces held, until the guest's watchdog gave up 150 s later). The released pieces still
// queued are the middle of that history: a new connection must not get them.
// Guests still connected hold the first part of this history and wait for the rest (guestquits 2026-11-28: one send
// to two guests, one quit after 5 batches; the other kept those 2,560 of 21,190 pieces in InGameData and reconnected
// when its watchdog gave up, 150 s later). "CoopHistoryDropped" tells them to throw that part away; it follows every
// piece already handed to their channel. Then the history goes out again (CoopTacticalNet.TransferDropped).
// Items queued behind the transfer and never released (the host's own handoff history during a relay, a merge) are
// whole: they go back to the engine's queue for the guests still connected, after "CoopHistoryDropped".
static function ConnectionClosed()
{
	local XComGameStateNetworkManager NetMgr;
	local array<XComGameStateNetworkManager.PendingGameData> Later;
	local array<byte> Params;
	local int Released, Dropped, HeldCount, i;

	if (!Active())
	{
		return;
	}
	NetMgr = `XCOMNETMANAGER;
	for (Released = 0; Released < NetMgr.OutGameData.Length && NetMgr.OutGameData[Released].PendingState == ePDS_Sent; Released++)
	{
	}
	NetMgr.OutGameData.Remove(0, Released);
	// the held pieces keep the queue's order, so every item from the first held piece that starts one (offset 0) on
	// was never released; the pieces before it end an item that was
	HeldCount = default.Held.Length;
	for (Dropped = 0; Dropped < HeldCount && default.Held[Dropped].BunchOffset != 0; Dropped++)
	{
	}
	Later = NetMgr.OutGameData;    // queued since the pacer's last tick
	default.Held.Remove(0, Dropped);
	NetMgr.OutGameData = default.Held;
	for (i = 0; i < Later.Length; i++)
	{
		NetMgr.OutGameData.AddItem(Later[i]);
	}
	`log("history transfer dropped: a connection closed;" @ HeldCount @ "pieces held," @ (HeldCount - Dropped) @ "of them queued again,"
		@ Released @ "released pieces removed from the queue",, 'CoopHandoff');
	EndTransfer();
	NetMgr.SendRemoteCommand("CoopHistoryDropped", Params);
	class'CoopTacticalNet'.static.TransferDropped();
}

static function EndTransfer()
{
	default.bRunning = false;
	default.bFrames = false;
	default.Held.Length = 0;
	default.bMarkDue = false;
	default.Awaiting.Length = 0;
}

defaultproperties
{
	TickGroup=TG_PostUpdateWork
	bAlwaysTick=true    // the network manager also runs while the game is paused
}
