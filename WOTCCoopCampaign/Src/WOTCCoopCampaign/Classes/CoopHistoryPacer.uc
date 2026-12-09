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
//           How: while a transfer runs, its pieces, and anything queued after them, wait here in order and go to
//           OutGameData in batches of BATCH_PIECES. Once TickOutData has handed a batch to the channel, the command
//           "CoopHistoryMark" follows it on the same reliable, ordered channel; a peer answers "CoopHistoryMarkAck"
//           when the mark arrives, so after every piece of the batch. A batch goes out once every peer answered the
//           mark of the batch before the newest one: at most two batches are in flight, the second only while marks
//           come back fast (SecondInFlight). The receiver still gets the engine's own pieces.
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
//           Batches are small, so the channel always has room for the commands sent between them: a beat, a feed
//           entry, a presence. The channel sends while fewer than 127 reliable bunches wait to be released and queues
//           the rest ahead of every later command, and the receiver answers each piece with a reliable bunch of its
//           own (+send follows +recv in the net probe), so its channel fills the same way. Under jitter that reorders
//           acks the engine's own ReceivedNak sends the first unacked bunch again at each out-of-order ack and ignores
//           the late ack of its older packet, and the acked bunches behind it stay counted until it is acked: a queue
//           drained at about 30 pieces a second. The native DLL's link part (DelayedNak) holds each NAK 100 ms, so the
//           late ack counts; a lost packet still holds the window for a round trip. With the engine's own NAKs, in run
//           20261208-114822-test_shared_turn-v1tebohf (60 ms lag, 40 ms variance, 1% loss) Bob's 394 turn-frame
//           pieces queued 270 deep, and the host heard none of his beats for 11 s, though every piece arrived. Whole
//           histories in batches of 512 held the host's beats the same way, 11 and 13 s in run
//           20261208-123852-test_shared_link_stream-34dqjvrg (the join's 629 pieces queued 390 deep, then the
//           mission's 696). A second batch in flight doubles the pieces per round trip on a clean link: a join of 7,445
//           pieces took 3.8 s, against 10.8 to 12.4 s in batches of 512 (test_bighistory_join, runs of 2026-12-04 to 07
//           and 20261208-131613-sqpu7doi). A mark that takes more than twice the fastest round trip of a mark on this
//           game's link (plus FAST_SLACK_SECONDS) waited behind bunches still unacked, and then one batch at a time
//           keeps the channel's queue short. The fastest trip is kept across transfers: measured per transfer, every
//           trip of a slow link was about 2 s, so 6 of 9 batches went out two at a time, 98 bunches in 0.2 s, and the
//           host's channel queued 89 (run 20261208-131642-test_shared_turn-chjqhbwf, 150 ms lag, 75 ms variance).
//           Every piece goes to every connection in the frame TickOutData takes it: it calls SendData (+0xe00f10) for
//           OutGameData[0] on each connection and then removes it (+0xe06083 to +0xe0615e), and SendData never reads
//           PendingGameData.ConnectionIndex. So a batch goes to every guest, and the batch after the next one waits
//           for every guest's answer (Peers): the slowest guest sets the pace.
//           A send of up to UNPACED_PIECES pieces that holds no whole history (a strategy merge) goes to the engine as
//           it is; shared-turn frames (TakeOver(true): a guest's to the host, the host's to every guest) of more than
//           one batch are paced.
//---------------------------------------------------------------------------------------
class CoopHistoryPacer extends Actor config(CoopCampaign);

// a send of up to this many pieces enters the channel at once (127 go out, 385 wait in its queue of 1024, far from
// full) unless it holds a whole history or shared-turn frames
const UNPACED_PIECES = 512;
// a batch and its mark leave most of the 127 bunches the channel sends before it queues to other commands
const BATCH_PIECES = 48;
// a second batch goes out before the first one's answer while the mark answered last took at most twice the
// link's fastest round trip plus this
const FAST_SLACK_SECONDS = 0.1;

// runtime state (config only so the default may be written)
var config bool bRunning;           // a transfer runs: until every peer answered the mark of its last batch
var config array<XComGameStateNetworkManager.PendingGameData> Held;    // pieces not handed to the engine yet, in order
var config int Mark;                // number of the newest batch released
var config bool bMarkDue;           // that batch's mark goes out once the engine has handed the batch to the channel
var config array<int> Awaiting;     // slots whose answer to the newest mark is missing (-1: any one peer)
var config array<int> Behind;       // slots whose answer to the mark before it is missing
var config array<int> FlightIndices;    // the HistoryIndex of every item with pieces in the newest batch
var config float MarkSentAt;        // RealTimeSeconds when the newest mark went out
var config float BehindSentAt;      // and the mark before it
var config float FastestTrip;       // the shortest round trip of a mark on this game's link (0: none since the last close)
var config float LastTrip;          // the round trip of the mark every peer answered last
var config int TransferPieces;      // pieces of the running transfer (stats for the log)
var config int TransferBatches;
var config int LaterPieces;         // pieces queued by others while the transfer ran
var config float TransferStart;
var config int Released;            // pieces of the running transfer handed to the engine so far
var config int SecondBatches;       // batches of the running transfer released with another one in flight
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
// bTurnFrames: the send holds shared-turn frames, which are paced from more than one batch on (the header).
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
// HistoryIndex an earlier item in the batch has pieces, or an item of the batch in flight (Busy) (the header: one
// HistoryIndex in flight at a time).
static function int BatchPieces(const out array<XComGameStateNetworkManager.PendingGameData> Queue, int Max,
	optional array<int> Busy)
{
	local int i;

	for (i = 0; i < Queue.Length && i < Max; i++)
	{
		if (Queue[i].BunchOffset != 0)
		{
			if (i == 0)
			{
				Busy.AddItem(Queue[0].HistoryIndex);    // the rest of an item: no other item of its index joins it
			}
			continue;
		}
		if (Busy.Find(Queue[i].HistoryIndex) != INDEX_NONE)
		{
			break;
		}
		Busy.AddItem(Queue[i].HistoryIndex);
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
	if (!Active() && NetMgr.OutGameData.Length <= (bTurnFrames ? BATCH_PIECES : UNPACED_PIECES) && !HoldsWhole(NetMgr.OutGameData))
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
		default.TransferPieces = NetMgr.OutGameData.Length;
		default.TransferBatches = 0;
		default.SecondBatches = 0;
		default.Released = 0;
		default.LaterPieces = 0;
		default.TransferStart = Now();
		default.ProgressAt = class'CoopDropWait'.static.Clock();
		`log("history transfer:" @ NetMgr.OutGameData.Length @ "pieces, in batches of" @ BATCH_PIECES,, 'CoopHandoff');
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
		default.MarkSentAt = Now();
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Mark, Params);
		// how far the transfer is, for the receiver's progress line (CoopStatusLine)
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Min(default.Released, default.TransferPieces), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.TransferPieces, Params);
		NetMgr.SendRemoteCommand("CoopHistoryMark", Params);
	}
	ForgetLeftPeers();
	if (default.bMarkDue || default.Behind.Length > 0)
	{
		return;
	}
	if (default.Held.Length == 0)
	{
		if (default.Awaiting.Length == 0)
		{
			`log("history transfer done:" @ default.TransferPieces @ "pieces in" @ default.TransferBatches @ "batches,"
				@ (Now() - default.TransferStart) @ "s;" @ default.LaterPieces @ "pieces queued meanwhile went after it;"
				@ default.SecondBatches @ "batches went out with another one in flight",, 'CoopHandoff');
			EndTransfer();
		}
		return;
	}
	if (default.Awaiting.Length == 0 || SecondInFlight())
	{
		Release(NetMgr);
	}
}

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

// A second batch may go out before the answer to the first: a mark came back since the last close, and the one every
// peer answered last took at most twice the link's fastest plus FAST_SLACK_SECONDS (the header: longer, it waited
// behind bunches the channel still holds)
static function bool SecondInFlight()
{
	return default.FastestTrip > 0 && default.LastTrip <= 2 * default.FastestTrip + FAST_SLACK_SECONDS;
}

static function Release(XComGameStateNetworkManager NetMgr)
{
	local XComGameStateNetworkManager.PendingGameData Piece;
	local array<int> Busy;
	local int Count, i;

	if (default.Awaiting.Length > 0)
	{
		Busy = default.FlightIndices;    // an item of an index of the batch in flight starts once that batch is in
	}
	Count = BatchPieces(default.Held, BATCH_PIECES, Busy);
	if (Count == 0)
	{
		return;
	}
	default.FlightIndices.Length = 0;
	for (i = 0; i < Count; i++)
	{
		Piece = default.Held[i];
		if (default.FlightIndices.Find(Piece.HistoryIndex) == INDEX_NONE)
		{
			default.FlightIndices.AddItem(Piece.HistoryIndex);
		}
		Piece.PendingState = ePDS_Sent;    // tags the piece as released; TickOutData and SendData do not read this field
		NetMgr.OutGameData.AddItem(Piece);
	}
	default.Held.Remove(0, Count);
	if (default.Awaiting.Length > 0)
	{
		default.SecondBatches++;
	}
	default.Behind = default.Awaiting;
	default.BehindSentAt = default.MarkSentAt;
	default.Awaiting.Length = 0;
	default.Released += Count;
	default.Mark++;
	default.TransferBatches++;
	default.bMarkDue = true;
}

// CoopHeartbeat.CheckDeaf: seconds since the running transfer started or a peer last answered one of its marks
static function int SinceProgress()
{
	return class'CoopDropWait'.static.Since(default.ProgressAt);
}

// The machines that answer a mark: the host for a guest; for the host, the guests with a slot (any one when
// none has a slot yet).
static function array<int> Peers()
{
	local array<int> Slots;

	if (class'CoopRole'.static.IsGuest())
	{
		Slots.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		return Slots;
	}
	Slots = class'CoopRole'.default.ConnectedSlots;
	if (Slots.Length == 0)
	{
		Slots.AddItem(-1);
	}
	return Slots;
}

// Host: a guest that left will not answer.
static function ForgetLeftPeers()
{
	local int i;

	if (class'CoopRole'.static.IsGuest())
	{
		return;
	}
	for (i = default.Awaiting.Length - 1; i >= 0; i--)
	{
		if (default.Awaiting[i] >= 0 && class'CoopRole'.default.ConnectedSlots.Find(default.Awaiting[i]) == INDEX_NONE)
		{
			default.Awaiting.Remove(i, 1);
		}
	}
	for (i = default.Behind.Length - 1; i >= 0; i--)
	{
		if (default.Behind[i] >= 0 && class'CoopRole'.default.ConnectedSlots.Find(default.Behind[i]) == INDEX_NONE)
		{
			default.Behind.Remove(i, 1);
		}
	}
}

// CoopTacticalNet: a peer received the mark AckMark. The channel is ordered, so a peer that answered the newest mark
// answered the one before it too.
static function OnMarkAck(int AckMark, int Slot)
{
	local int Idx;

	if (AckMark == default.Mark)
	{
		Idx = WaitIndex(default.Awaiting, Slot);
		if (Idx != INDEX_NONE)
		{
			default.Awaiting.Remove(Idx, 1);
			default.ProgressAt = class'CoopDropWait'.static.Clock();
			if (default.Awaiting.Length == 0)
			{
				NoteTrip(default.MarkSentAt);
			}
		}
	}
	if (AckMark == default.Mark || AckMark == default.Mark - 1)
	{
		Idx = WaitIndex(default.Behind, Slot);
		if (Idx != INDEX_NONE)
		{
			default.Behind.Remove(Idx, 1);
			default.ProgressAt = class'CoopDropWait'.static.Clock();
			if (default.Behind.Length == 0)
			{
				NoteTrip(default.BehindSentAt);
			}
		}
	}
}

// Where Slot's answer counts in Waiting: its own entry, else the one of any peer (-1)
static function int WaitIndex(const out array<int> Waiting, int Slot)
{
	local int Idx;

	Idx = Waiting.Find(Slot);
	return Idx != INDEX_NONE ? Idx : Waiting.Find(-1);
}

// Every peer answered the mark sent at SentAt
static function NoteTrip(float SentAt)
{
	default.LastTrip = Now() - SentAt;
	if (default.FastestTrip <= 0 || default.LastTrip < default.FastestTrip)
	{
		default.FastestTrip = default.LastTrip;
	}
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

	default.FastestTrip = 0;    // the link's fastest trip was set by guests that may have left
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
	default.Held.Length = 0;
	default.bMarkDue = false;
	default.Awaiting.Length = 0;
	default.Behind.Length = 0;
	default.FlightIndices.Length = 0;
}

defaultproperties
{
	TickGroup=TG_PostUpdateWork
	bAlwaysTick=true    // the network manager also runs while the game is paused
}
