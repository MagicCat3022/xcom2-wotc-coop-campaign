//---------------------------------------------------------------------------------------
//  FILE:    CoopSession.uc
//  PURPOSE: Co-op state shared by both players for the whole game session.
//           Strategy sync, first version: the player holding the baton is the authority;
//           the frames it adds to the history, and the objects the game changes outside a
//           frame (SweepInPlace), are sent to the partner in batches as merge game states,
//           each announced by "CoopAlign" with a fingerprint of the campaign (Fingerprint)
//           so the receiver can detect divergence. The baton moves on request (see BatonEpoch).
//           A divergence on the Avenger heals by itself: the host's whole campaign replaces the guests' copies
//           (CoopResync).
//           A plain Object kept alive by the network manager's and history's delegate
//           arrays (delegates bound to Actors would leak the World across map loads).
//---------------------------------------------------------------------------------------
class CoopSession extends Object config(CoopCampaign);

var config bool bInited;       // config only so the default may be written; never saved
var config bool bHasBaton;
var config bool bApplyingRemote;
var config int LocalFramesWithoutBaton;
var config bool bEnterAsMirror; // read by CoopHeadquartersGame on the next Avenger load
var config int LastHandledFrame; // history hooks are re-added every map; a frame is handled once

// Baton handoff: the holder answers "CoopBatonRequest" by dropping the baton and sending
// "CoopBatonGrant" (epoch, fingerprint, highest ObjectID, receiver's slot, giver's slot). Commands overtake merge states,
// so the receiver takes the baton only when its fingerprint and highest ObjectID have caught
// up with the grant and no remote frame arrived for GrantQuietSeconds; otherwise it could
// create objects before it knows the holder's last ObjectIDs. Counting merge states does
// not work: frames from one tick may arrive as one merge, so commands and merges differ in
// number. While the grant is in flight neither side holds the baton.
// 3-4 players: guests connect only to the host, and the host's commands reach every guest. Every grant and every
// answer to a request names its receiver, and only that player acts on it. The host passes a guest's request on to
// the guest with control (HolderSlot), and a guest's answer or grant on to the other guests. A guest's batches reach
// only the host: the host sends them on (RelayObjects) once that guest has given control away, to the host or to
// another guest. Sent while that guest still holds control, they would come back to it and overwrite its newer frames.
var config int BatonEpoch;
var config bool bGrantPending;       // a grant to this machine waits for the holder's frames (TryAcceptGrant)
var config bool bPassOnGrant;        // host: a guest's grant to another guest waits for that guest's frames, then goes on
var config int GrantTo;              // the receiver the grant waiting here names
var config int HolderSlot;           // the player with control as this machine last learned it: taken, granted or passed on
var config int GrantUnacked;         // the epoch of this machine's last grant its receiver has not acknowledged; 0 = none
var config int TestBatchHoldSeconds; // test hook (@holdbatch): the next batch is held this long
var config int BatchHeldUntil;       // wall clock (CoopDropWait.Clock) the held batch goes out; 0 = none
var config string GrantFp;
var config int GrantMaxID;
var config float LastRemoteFrameTime;
var config int GrantAt;              // wall clock when the grant arrived (CoopMissionLoading.ClockSeconds)
var config array<int> RelayObjects; // host, 3-4 players: objects of a guest's batches the other guests have not got yet
const GrantQuietSeconds = 1.0;
// The holder's frames sent before a grant arrive within seconds; a grant that waits longer on a mismatch never
// completes by itself: the copies differ, and a resync (CoopResync) brings them together.
const GrantResyncSeconds = 15;
const GrantRetrySeconds = 2.0;

var config array<int> BatchObjects;    // ObjectIDs touched since the last flush (OnNewGameState)
var config int BatchFrames;
var config bool bFlushScheduled;
var config bool bGrantAfterFlush;     // a grant waits for a save to finish (GrantBaton)
var config int GrantAfterFlushTo;     // the player that grant goes to
var config int GrantAfterFlushKind;   // the request that grant answers (GrantBaton's Kind, SoldierID and Work)
var config int GrantAfterFlushSoldier;
var config int GrantAfterFlushWork;
const BatchDelaySeconds = 0.2;

// The holder's objects of the fingerprint's parts and their hashes (CoopFingerprint.ObjectIDs/ObjectHashes) as its
// last batch left them (SweepInPlace)
var config array<int> SweepIDs;
var config array<int> SweepHashes;

var config int AlignTarget;          // frame the next merge should land in (AlignHistory)

// Follow mode (CoopFollow): batch frames are numbered by the holder's history index, which the partner's align matches.
var config int LastBatchFrame;       // the frame of the newest batch this machine submitted (FlushBatch)
var config int PendingBatch;         // the frame the last "CoopAlign" announced for the next merge
var config int AppliedBatch;         // the frame of the last merge applied here
var config int RemoteFrames;         // frames the partner's aligns and merges (with the merge's handling) added here

// One merge state in flight at a time: the receiver answers each one with "CoopMergeAck".
// Two batches sent 0.23 s apart arrived as one merge callback (test "projects" in the suite:
// two "CoopAlign" handled, one merge received; the first batch's object was lost). Frames
// made meanwhile wait in the next batch; a merge not acknowledged in time is sent again.
// The host's merge goes to every guest, so it is in flight until each guest it went to answered or left
// (MergeAckSlots): with 3-4 players the first guest's answer let the next batch go out while the other guest was still
// taking a whole-campaign merge, and that guest's next "CoopAlign" and merge came in with it (runs
// 20261209-194437-test_debrief_three-720sy_zu and 20261209-200427-test_relay_rejoin-o8pjbr57, Launch-C.log: DESYNC).
var config bool bMergeInFlight;
var config float MergeSentTime;
var config array<int> InFlightObjects;
var config array<int> MergeAckSlots;    // host: the guests whose "CoopMergeAck" the merge in flight waits for
const MergeAckTimeoutSeconds = 5.0;

// Host: the guests' squad orders (CoopSquadEdit) whose frames are in the batch, as player and sequence pairs. The batch's
// "CoopAlign" names them, so each sender knows the batch settles its order before the batch lands (CoopOptimism).
var config array<int> BatchSettles;
var config array<int> InFlightSettles;

var config bool bGrantRequested;     // partner asked while an edit screen was open here (CoopEditGate)
var config int RequestFromSlot;      // the player whose request waits for this holder's edit screens (bGrantRequested)
var config int RequestKind;          // that request's kind (REQUEST_ASK...), soldier and work (CoopActivity.WorkCode)
var config int RequestSoldier;
var config int RequestWork;
var config bool bRequestSent;        // we asked and have not received the baton yet
var config bool bRequestQueued;      // the holder answered "CoopBatonDeferred": it hands over after its edit screen
var config float RequestTime;
const RequestTimeoutSeconds = 10.0;  // no answer at all: let the player ask again
var config name WaitingScreenClass;  // edit screen waiting for the baton behind the wait dialog

// A request's kind ("CoopBatonRequest"). REQUEST_ASK: the holder's player decides (CoopBatonPrompt). REQUEST_TAKE: the
// host takes control; it goes first and waits only for the holder's edit screens, launch and flight. REQUEST_SOLDIER: a
// guest opened a screen of one of its own soldiers (CoopEditGate; CoopGuestRights closed the other players' already). The
// holder hands control over at once when that breaks nothing it does, and asks its player otherwise (HolderBusy): a scan
// stops at the handover, and an edit screen holds control until it closes. The host in Squad Select lends control for a
// soldier of that guest in the squad (CoopSquadLend).
const REQUEST_ASK = 0;
const REQUEST_TAKE = 1;
const REQUEST_SOLDIER = 2;

// The sender's fingerprint for the next merge, carried by "CoopAlign" (handled before the
// merge sent after it) and compared when that merge has been applied. Not a queue: a lost
// merge must not shift the comparison of every later one.
var string ExpectedRemoteFp;

static function Init()
{
	local CoopSession Session;
	local XComGameStateNetworkManager NetMgr;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Session = new class'CoopSession';
	NetMgr = `XCOMNETMANAGER;
	NetMgr.AddReceiveMergeGameStateDelegate(Session.OnReceiveMergeGameState);
	NetMgr.AddReceiveRemoteCommandDelegate(Session.OnRemoteCommand);
	NetMgr.AddNotifyConnectionClosedDelegate(Session.OnConnectionClosed);
	class'CoopResync'.static.Init();
	`log("session ready",, 'CoopCampaign');
}

// The partner is gone (quit, crash, lost connection; seen about 3 s after its process was
// killed, test "rejoin-explore"). Everything in flight between the two is dropped. The host
// takes the baton back: a client that died holding it left nobody able to change the
// campaign, and the host's own changes were not sent after the client came back
// (supplies 4005 on the host, 4000 on the rejoined client). The client rejoins by
// receiving the whole history again. A connection that never logged in was no partner's
// (CoopRole.IsStranger): its close changes nothing. A guest's own close drops the baton (GuestAtClose).
// 3-4 players: while a guest other than the closed connection's stays connected, the roll call names who left, and the
// host takes control back only when that guest held it (GuestsGone). A guest's connection can close after the roll call
// took that guest off ConnectedSlots (a closed Steam session: CoopSteamJoin.HostGuestGone; a claimed slot:
// CoopJoin.RollCallEnded), so the closed connection's own slot does not count as a guest that stays. When the closed
// connection's guest held control or was getting it, the host takes control at once: that guest dropped it at its own
// close, and may reconnect before the roll call ends, which then finds nobody gone.
function OnConnectionClosed(int ConnectionIdx)
{
	local array<int> Staying;
	local array<byte> Params;
	local int Slot;
	local bool bGuest;

	if (class'CoopRole'.static.IsStranger(ConnectionIdx))
	{
		return;
	}
	bGuest = GuestAtClose();
	if (!bGuest)
	{
		Slot = class'CoopJoin'.static.ConnectionSlot(ConnectionIdx);
		Staying = class'CoopRole'.default.ConnectedSlots;
		Staying.RemoveItem(Slot);
		if (Staying.Length > 0)
		{
			if (!default.bHasBaton && (Slot == default.HolderSlot || (default.bPassOnGrant && Slot == default.GrantTo)))
			{
				`log("connection closed: player" @ Slot @ "had control; another guest stays, and the host takes it back",, 'CoopCampaign');
				default.bGrantPending = false;
				SetBaton(true);
				`XCOMNETMANAGER.SendRemoteCommand("CoopBatonTaken", Params);
				return;
			}
			`log("connection closed: another guest stays; the roll call decides who has control",, 'CoopCampaign');
			return;
		}
	}
	default.bGrantPending = false;
	default.bGrantRequested = false;
	default.bGrantAfterFlush = false;
	class'CoopGeoWatch'.default.bScanPaused = false;    // the grant that waited is void: no scan stops for it
	default.GrantUnacked = 0;
	default.bRequestSent = false;
	default.bRequestQueued = false;
	default.bMergeInFlight = false;
	default.InFlightObjects.Length = 0;
	default.BatchObjects.Length = 0;
	default.BatchFrames = 0;
	ExpectedRemoteFp = "";
	if (bGuest)
	{
		`log("connection closed: the host left; this copy of the campaign is no longer shared",, 'CoopCampaign');
		class'CoopResync'.static.HostLost();
		SetBaton(false);
		return;
	}
	`log("connection closed: the partner left; the host takes the baton back (had it: " $ (default.bHasBaton ? "yes" : "no") $ ")",, 'CoopCampaign');
	if (!default.bHasBaton)
	{
		SetBaton(true);
	}
}

// This game's side of a closed connection: true on a guest, whose connection to the host closed. The role, not whether
// this game entered the Avenger: a guest that joined during a mission had not, took the baton at the host's close for
// the return, and its Avenger's first frames, with the host's campaign as it was before the return, went over the
// host's newer campaign (runs 20261201-181853-test_guide_campaign-xglb_tvi, 20261202-041851-test_guide_campaign-ufxe3yal).
// CoopRoster.MySlot holds while a guest connects or reconnects. CoopLink.GuestStop clears the host's address before it
// disconnects, and the slot the host gave (CoopRole.AssignedSlot) stays until CoopJoin's close handler, which the
// engine calls after this one (CoopHarness.PostBeginPlay starts CoopSession before CoopJoin).
static function bool GuestAtClose()
{
	return class'CoopRoster'.static.MySlot() != class'XComGameState_CoopCampaign'.const.SLOT_HOST
		|| class'CoopRole'.default.AssignedSlot > 0;
}

// ResetHistory (new campaign, loading a save) drops the history's delegates, so this is
// called on every map. A duplicate hook is harmless: OnNewGameState handles a frame once.
static function HookHistory()
{
	local CoopSession Hook;

	Hook = new class'CoopSession';
	`XCOMHISTORY.RegisterOnNewGameStateDelegate(Hook.OnNewGameState);
	default.LastHandledFrame = `XCOMHISTORY.GetNumGameStates() - 1; // indices restart after a reset
	class'CoopOptimism'.static.Reset("a new history on this map");
	// the loaded history holds every batch merged before it
	default.LastBatchFrame = 0;
	default.PendingBatch = 0;
	default.AppliedBatch = `XCOMHISTORY.GetCurrentHistoryIndex();
	// a map load destroys a pending CoopFlushTimer; send what it was waiting for
	if (default.bFlushScheduled)
	{
		FlushBatch();
	}
}

static function SetBaton(bool bHolder)
{
	default.bHasBaton = bHolder;
	`log("baton=" $ (bHolder ? "mine" : "partner"),, 'CoopCampaign');
	if (bHolder)
	{
		default.HolderSlot = class'CoopRoster'.static.MySlot();
		default.bPassOnGrant = false;
		default.bRequestSent = false;
		default.bRequestQueued = false;
		default.GrantUnacked = 0;
		class'CoopSquadLend'.static.Returned();    // before the wait dialog closes: Squad Select draws at once, whatever covers it
		class'CoopEditGate'.static.CloseWaitDialog();
		SweepInPlace(true);
		if (default.RelayObjects.Length > 0)
		{
			RelayGuestBatches();
		}
	}
	class'CoopBatonPanel'.static.RefreshAll();
}

// Host, 3-4 players: the objects of a guest's batches go to the guests in the next batch once that guest has given
// control away or left (SetBaton, TryAcceptGrant).
static function RelayGuestBatches()
{
	local int ObjectID;

	foreach default.RelayObjects(ObjectID)
	{
		if (default.BatchObjects.Find(ObjectID) == INDEX_NONE)
		{
			default.BatchObjects.AddItem(ObjectID);
		}
	}
	`log("relaying" @ default.RelayObjects.Length @ "objects of a guest's batches to the guests",, 'CoopCampaign');
	RescheduleFlush();
	default.RelayObjects.Length = 0;
}

// Host, 3-4 players: the roll call after a closed connection found the guests Gone (CoopRole.RollCallDone). The host
// takes control back only when one of them held it or was getting it: while another guest holds it, the host stays out,
// so that guest stays the only holder and its batches do not come back to it.
static function GuestsGone(array<int> Gone)
{
	local array<byte> Params;

	if (default.bHasBaton)
	{
		if (default.bGrantRequested && Gone.Find(default.RequestFromSlot) != INDEX_NONE)
		{
			default.bGrantRequested = false;
		}
		if (default.bGrantAfterFlush && Gone.Find(default.GrantAfterFlushTo) != INDEX_NONE)
		{
			default.bGrantAfterFlush = false;
			class'CoopGeoWatch'.default.bScanPaused = false;
		}
		class'CoopSquadLend'.static.EndIfGone();
		return;
	}
	if (Gone.Find(default.HolderSlot) == INDEX_NONE && !(default.bPassOnGrant && Gone.Find(default.GrantTo) != INDEX_NONE))
	{
		return;
	}
	`log("baton: player" @ default.HolderSlot @ "had control and left; the host takes it back",, 'CoopCampaign');
	default.bGrantPending = false;
	SetBaton(true);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonTaken", Params);
}

// The baton is on its way: this machine asked for it, waits to take a grant, holds a grant back for a save or a held
// batch, or granted it and the receiver has not acknowledged taking it.
static function bool BatonMoving()
{
	return default.bRequestSent || default.bGrantPending || default.bPassOnGrant || default.bGrantAfterFlush || default.GrantUnacked != 0;
}

// Called by CoopPlayersPanel's refresh timer.
static function CheckRequestTimeout()
{
	if (default.bRequestSent && !default.bRequestQueued && !default.bGrantPending
		&& Now() - default.RequestTime > RequestTimeoutSeconds)
	{
		default.bRequestSent = false;
		`log("baton request: no answer, may ask again",, 'CoopCampaign');
	}
}

// bForce: take it without the holder's yes (the host always). A guest's request for one of its own soldiers (SoldierID,
// Work: CoopActivity.WorkCode) gets control at once when that breaks nothing the holder does (REQUEST_SOLDIER). Any
// other request from a guest shows the holder a Yes/No (CoopBatonPrompt).
static function RequestBaton(optional bool bForce, optional int SoldierID, optional int Work)
{
	local array<byte> Params;
	local int Kind;

	if (default.bHasBaton)
	{
		`log("baton request: already mine",, 'CoopCampaign');
		return;
	}
	if (default.bRequestSent)
	{
		`log("baton request: already sent",, 'CoopCampaign');
		return;
	}
	Kind = REQUEST_ASK;
	if (bForce || class'CoopRole'.static.IsHost())
	{
		Kind = REQUEST_TAKE;    // the host can always take it back
	}
	else if (SoldierID > 0)
	{
		Kind = REQUEST_SOLDIER;
	}
	default.bRequestSent = true;
	default.bRequestQueued = false;
	default.RequestTime = Now();
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
	if (Kind == REQUEST_SOLDIER)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(-1, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(SoldierID, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Work, Params);
	}
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonRequest", Params);
	`log("baton requested" @ (Kind == REQUEST_TAKE ? "(taking it)" : (Kind == REQUEST_SOLDIER ? "(for soldier " $ SoldierID $ ")" : "(asking)")),, 'CoopCampaign');
}

// The holder answers a guest's soldier request with a Yes/No instead of control at once: handing over now would stop
// its scan, its edit screen, launch or flight holds control, or its player is answering another request.
static function bool HolderBusy()
{
	return class'CoopEditGate'.static.IsEditing() || class'CoopGeoWatch'.static.Scanning() || class'CoopBatonPrompt'.default.bOpen;
}

// The request of player FromSlot waits for this holder's edit screens, launch and flight (CoopEditGate.ReleaseDeferred
// grants it). The asker learns what the holder does. The host's take did not ask this player: a toast says when control
// goes.
static function DeferRequest(int FromSlot, int Kind, int SoldierID, int Work)
{
	default.bGrantRequested = true;
	default.RequestFromSlot = FromSlot;
	default.RequestKind = Kind;
	default.RequestSoldier = SoldierID;
	default.RequestWork = Work;
	AnswerRequest("CoopBatonDeferred", FromSlot, -1, class'CoopActivity'.static.LocalText());
	`log("baton request deferred: edit screen open",, 'CoopCampaign');
	if (Kind == REQUEST_TAKE)
	{
		class'CoopRoster'.static.Toast(Repl(class'CoopBatonPanel'.default.m_strYouAsked, "%NAME", class'CoopRoster'.static.DisplayName(FromSlot)));
	}
}

// Gives control to player ToSlot, who asked with a request of Kind (REQUEST_ASK...) for SoldierID and Work. A scan on
// this Geoscape stops as the grant goes out, and both players get a toast that says why (CoopGeoWatch.ScanStopped).
static function GrantBaton(int ToSlot, optional int Kind, optional int SoldierID, optional int Work)
{
	local array<byte> Params;

	CommitClock(); // still the holder: the clock frame goes out before the grant
	if (`ONLINEEVENTMGR.SaveInProgress())
	{
		// the last batch cannot go out during a save (see FlushBatch); grant once it has
		default.bGrantAfterFlush = true;
		default.GrantAfterFlushTo = ToSlot;
		default.GrantAfterFlushKind = Kind;
		default.GrantAfterFlushSoldier = SoldierID;
		default.GrantAfterFlushWork = Work;
		RescheduleFlush();
		`log("baton grant waits for the save to finish",, 'CoopCampaign');
		return;
	}
	if (class'CoopRoster'.static.HoldMerges())
	{
		// the batch is held until a campaign send and the guests' loads end (FlushBatch); the grant goes out with it,
		// so the guest's wait (GrantResyncSeconds) never counts a hold
		default.bGrantAfterFlush = true;
		default.GrantAfterFlushTo = ToSlot;
		default.GrantAfterFlushKind = Kind;
		default.GrantAfterFlushSoldier = SoldierID;
		default.GrantAfterFlushWork = Work;
		RescheduleFlush();
		`log("baton grant waits for the held batch",, 'CoopCampaign');
		return;
	}
	if (!class'CoopHeartbeat'.static.HostLive())
	{
		default.bGrantAfterFlush = true;
		default.GrantAfterFlushTo = ToSlot;
		default.GrantAfterFlushKind = Kind;
		default.GrantAfterFlushSoldier = SoldierID;
		default.GrantAfterFlushWork = Work;
		RescheduleFlush();
		`log("baton grant waits: the host may count this game as gone",, 'CoopCampaign');
		return;
	}
	if (class'CoopGeoWatch'.static.StopScan())
	{
		class'CoopGeoWatch'.static.ScanStopped(ToSlot, Kind, SoldierID, Work);
	}
	class'CoopSquadEdit'.static.Process();    // the host applies the guests' orders still queued: control goes away
	FlushBatch();
	SetBaton(false);
	default.bGrantRequested = false;
	default.HolderSlot = ToSlot;
	default.BatonEpoch++;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BatonEpoch, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Fingerprint(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(MaxObjectID(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ToSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonGrant", Params);
	default.GrantUnacked = default.BatonEpoch;
	`log("baton granted epoch=" $ default.BatonEpoch @ "fp=" $ Fingerprint() @ "maxID=" $ MaxObjectID() @ "to player" @ ToSlot,, 'CoopCampaign');
}

// Guest: the host holds the baton ("CoopBatonTaken", or a resync's "CoopResyncFp"). A grant still pending here is void,
// and a baton taken here in the meantime goes back: one copy holds it. A request still waiting here is void too: the
// player it went to does not hold control (a holder that left, GuestsGone), and the guest may ask again.
static function HostTookBaton(string Why)
{
	if (default.bRequestSent || default.bRequestQueued)
	{
		default.bRequestSent = false;
		default.bRequestQueued = false;
		`log("baton request void:" @ Why,, 'CoopCampaign');
		class'CoopEditGate'.static.RequestDenied(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			@ "took command");
	}
	if (default.bGrantPending)
	{
		default.bGrantPending = false;
		`log("baton grant void:" @ Why,, 'CoopCampaign');
	}
	if (default.bHasBaton)
	{
		// still the holder: the scan's frame is dropped with the batch, and the host's campaign has the scan as it was
		if (class'CoopGeoWatch'.static.StopScan())
		{
			class'CoopGeoWatch'.static.ScanStopped(class'XComGameState_CoopCampaign'.const.SLOT_HOST, REQUEST_TAKE, 0, 0);
		}
		DropBaton();
		`log("baton dropped:" @ Why $ "; frames not sent yet are dropped",, 'CoopCampaign');
	}
}

// Gives up the baton without a grant: the host's campaign wins, so the batch not sent yet is dropped.
static function DropBaton()
{
	SetBaton(false);
	default.BatchObjects.Length = 0;
	default.BatchFrames = 0;
	default.InFlightObjects.Length = 0;
	default.bMergeInFlight = false;
	default.bGrantAfterFlush = false;
	default.bGrantRequested = false;
}

// Highest ObjectID in the history. Unlike History.GetNextObjectID() it allocates nothing.
static function int MaxObjectID()
{
	local XComGameState_BaseObject StateObject;
	local int MaxID;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		MaxID = Max(MaxID, StateObject.ObjectID);
	}
	return MaxID;
}

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().TimeSeconds;
}

// Takes a received grant once the holder's frames sent before it have been applied. The host passes a guest's grant to
// another guest on at that point, with the giver's batches it relays (RelayGuestBatches); while FlushBatch holds those
// (a save, a guest's load), the grant waits too, so the receiver's wait (GrantResyncSeconds) never counts the hold. A
// grant to a player who already left (it was promised control and quit) does not go on: the host takes control.
// Retried on every merge state and by a timer while waiting for the frames, the quiet period or the held batch.
function TryAcceptGrant()
{
	local array<byte> Params;
	local string LocalFp;
	local int LocalMaxID;
	local float Quiet;
	local int Waited;

	if (!default.bGrantPending && !default.bPassOnGrant)
	{
		return;
	}
	// a guest's own frames (CoopOptimism) are not the holder's: the grant waits for the host's answers to its orders
	if (class'CoopOptimism'.default.Pending.Length > 0)
	{
		`log("baton grant waiting for the host's answer to own orders:" @ class'CoopOptimism'.static.PendingList(),, 'CoopCampaign');
		Waited = class'CoopResync'.static.SecondsSince(default.GrantAt);
		if (Waited >= GrantResyncSeconds)
		{
			class'CoopResync'.static.Mismatch("baton grant waited" @ Waited @ "s for the host's answer to own orders:"
				@ class'CoopOptimism'.static.PendingList());
		}
		else if (!class'CoopGrantRetry'.static.Pending())
		{
			class'CoopGrantRetry'.static.Schedule(self, GrantRetrySeconds);
		}
		return;
	}
	LocalFp = Fingerprint();
	LocalMaxID = MaxObjectID();
	if (LocalFp != default.GrantFp || LocalMaxID < default.GrantMaxID)
	{
		`log("baton grant waiting: local=" $ LocalFp @ "maxID=" $ LocalMaxID @ "grant=" $ default.GrantFp @ "maxID=" $ default.GrantMaxID,, 'CoopCampaign');
		Waited = class'CoopResync'.static.SecondsSince(default.GrantAt);
		if (Waited >= GrantResyncSeconds)
		{
			class'CoopResync'.static.Mismatch("baton grant waited" @ Waited @ "s: local=" $ LocalFp @ "maxID=" $ LocalMaxID
				@ "grant=" $ default.GrantFp @ "maxID=" $ default.GrantMaxID);
		}
		else if (!class'CoopGrantRetry'.static.Pending())
		{
			class'CoopGrantRetry'.static.Schedule(self, GrantRetrySeconds);
		}
		return;
	}
	Quiet = Now() - default.LastRemoteFrameTime;
	if (Quiet < GrantQuietSeconds)
	{
		`log("baton grant caught up, waiting for quiet:" @ Quiet,, 'CoopCampaign');
		class'CoopGrantRetry'.static.Schedule(self, GrantQuietSeconds - Quiet + 0.05f);
		return;
	}
	if (default.bPassOnGrant)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(default.GrantTo) == INDEX_NONE)
		{
			`log("baton grant epoch=" $ default.BatonEpoch @ "to player" @ default.GrantTo @ "who left: the host takes control",, 'CoopCampaign');
			SetBaton(true);
			`XCOMNETMANAGER.SendRemoteCommand("CoopBatonTaken", Params);
			return;
		}
		if (default.RelayObjects.Length > 0)
		{
			RelayGuestBatches();
		}
		if (`ONLINEEVENTMGR.SaveInProgress() || class'CoopRoster'.static.HoldMerges())
		{
			`log("baton grant to player" @ default.GrantTo @ "waits for the held batch",, 'CoopCampaign');
			if (!class'CoopGrantRetry'.static.Pending())
			{
				class'CoopGrantRetry'.static.Schedule(self, GrantRetrySeconds);
			}
			return;
		}
		default.bPassOnGrant = false;
		default.HolderSlot = default.GrantTo;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BatonEpoch, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(default.GrantFp, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.GrantMaxID, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.GrantTo, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopBatonGrant", Params);
		`log("baton grant epoch=" $ default.BatonEpoch @ "to player" @ default.GrantTo @ "passed on",, 'CoopCampaign');
		return;
	}
	default.bGrantPending = false;
	SetBaton(true);
	class'CoopRoster'.static.Toast("You have command");
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuSelect");
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BatonEpoch, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonAck", Params);
}

// Inside a mission the strategy batch is off: the tactical layer sends the mission history and
// partial histories itself (CoopTacticalNet). A batch sent while the host generated the mission map
// crashed it ("Object is not packaged: XComGameState_EnvironmentDamage None" in SendMergeGameState
// right after "Finished Map Streaming", test run 2026-11-12, scenario mission).
static function bool InTactical()
{
	local XComGameInfo Game;

	Game = XComGameInfo(class'WorldInfo'.static.GetWorldInfo().Game);
	return Game != none && X2TacticalGameRuleset(Game.GameRuleset) != none;
}

static function bool IsConnected()
{
	return `XCOMNETMANAGER.HasServerConnection() || `XCOMNETMANAGER.HasClientConnection();
}

function OnNewGameState(XComGameState NewGameState)
{
	local XComGameState_BaseObject StateObject;

	if (NewGameState.HistoryIndex <= default.LastHandledFrame && NewGameState.HistoryIndex > 0)
	{
		return;
	}
	default.LastHandledFrame = NewGameState.HistoryIndex;
	if (default.bApplyingRemote || InTactical())
	{
		return;
	}
	class'CoopQueuedPopups'.static.NoteLocalFrame(NewGameState);
	if (!IsConnected())
	{
		return;
	}
	if (!default.bHasBaton)
	{
		default.LocalFramesWithoutBaton++;
		`log("local frame without baton:" @ NewGameState.GetContext().SummaryString()
			@ "total=" $ default.LocalFramesWithoutBaton,, 'CoopCampaign');
		return;
	}
	if (`XCOMHISTORY.GetStartState() != none)
	{
		return; // still building a start state (tactical/strategy start), not a normal frame
	}
	class'CoopAvengerFeed'.static.FrameMade(NewGameState);
	// Frames are not sent one by one: the network layer lost most of a 10- and a 20-frame
	// burst (test "burst-2", 30 sent, 3 merge callbacks). The objects a frame touched are
	// collected and sent as one merge state with their newest versions (see FlushBatch).
	foreach NewGameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (default.BatchObjects.Find(StateObject.ObjectID) == INDEX_NONE)
		{
			default.BatchObjects.AddItem(StateObject.ObjectID);
		}
	}
	default.BatchFrames++;
	if (default.BatchObjects.Length > 0)
	{
		RescheduleFlush();
	}
}

static function RescheduleFlush()
{
	if (!default.bFlushScheduled)
	{
		default.bFlushScheduled = true;
		class'CoopFlushTimer'.static.Schedule(BatchDelaySeconds);
	}
}

// Nothing collected waits for a flush and the partner acknowledged the last merge sent (CoopMergeAck).
static function bool BatchSettled()
{
	return default.BatchObjects.Length == 0 && !default.bMergeInFlight;
}

// Sends everything collected since the last flush as one merge state: the newest
// version of every touched object (removed objects as removals), then one fingerprint.
// Also called right before a grant, so the partner has it all before it takes the baton.
static function FlushBatch()
{
	local XComGameStateHistory History;
	local XComGameState Batch;
	local XComGameState_BaseObject StateObject;
	local array<byte> AlignParams;
	local int ObjectID, Frames, i;
	local string Fp;

	default.bFlushScheduled = false;
	if (InTactical())
	{
		default.BatchObjects.Length = 0; // see InTactical; the mission history carries these objects
		default.BatchFrames = 0;
		default.BatchSettles.Length = 0;
		default.bMergeInFlight = false;
		return;
	}
	if (`ONLINEEVENTMGR.SaveInProgress())
	{
		// sending while a save runs crashed the client (CoopAutosaveMgr); try again shortly
		RescheduleFlush();
		return;
	}
	// a guest between the campaign and its Avenger: a merge that reached it right after the campaign history and
	// just before its Avenger map load crashed it ("GettingNameData", squadshow 2026-11-19; the host was changing the
	// squad as the guest joined). Hold the batch until the guest says its map is up (CoopRoster), at most 60 s.
	if (class'CoopRoster'.static.HoldMerges())
	{
		RescheduleFlush();
		return;
	}
	if (default.BatchObjects.Length > 0 && default.TestBatchHoldSeconds > 0)
	{
		default.BatchHeldUntil = Max(1, class'CoopDropWait'.static.Clock() + default.TestBatchHoldSeconds);
		`log("test: holding the batch of" @ default.BatchObjects.Length @ "objects" @ default.TestBatchHoldSeconds @ "s (TestBatchHoldSeconds)",, 'CoopCampaign');
		default.TestBatchHoldSeconds = 0;
	}
	if (default.BatchHeldUntil > 0)
	{
		if (default.BatchObjects.Length > 0 && class'CoopDropWait'.static.Since(default.BatchHeldUntil) < 0)
		{
			RescheduleFlush();
			return;
		}
		default.BatchHeldUntil = 0;
	}
	// a guest whose host may count it as gone sends no batch (CoopHeartbeat.HostLive): the host applies a merge before
	// the mod sees it, also one that comes on a connection the host closed
	if (!class'CoopHeartbeat'.static.HostLive())
	{
		RescheduleFlush();
		return;
	}
	if (default.bGrantAfterFlush)
	{
		default.bGrantAfterFlush = false;
		GrantBaton(default.GrantAfterFlushTo, default.GrantAfterFlushKind, default.GrantAfterFlushSoldier, default.GrantAfterFlushWork); // flushes the batch itself before granting
		return;
	}
	if (!IsConnected())
	{
		default.BatchObjects.Length = 0;
		default.BatchFrames = 0;
		default.BatchSettles.Length = 0;
		default.bMergeInFlight = false;
		return;
	}
	ForgetLeftMergeAcks();
	if (default.bMergeInFlight)
	{
		if (Now() - default.MergeSentTime < MergeAckTimeoutSeconds)
		{
			RescheduleFlush(); // keep collecting; poll for the ack (or the timeout)
			return;
		}
		`log("merge not acknowledged after" @ int(MergeAckTimeoutSeconds) @ "s, sending its objects again",, 'CoopCampaign');
		foreach default.InFlightObjects(ObjectID)
		{
			if (default.BatchObjects.Find(ObjectID) == INDEX_NONE)
			{
				default.BatchObjects.AddItem(ObjectID);
			}
		}
		for (i = 0; i < default.InFlightSettles.Length; i++)
		{
			default.BatchSettles.AddItem(default.InFlightSettles[i]);
		}
		default.bMergeInFlight = false;
	}
	if (default.bHasBaton)
	{
		SweepInPlace();
	}
	if (default.BatchObjects.Length == 0)
	{
		default.BatchFrames = 0;
		return;
	}
	History = `XCOMHISTORY;
	Batch = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop batch");
	foreach default.BatchObjects(ObjectID)
	{
		StateObject = History.GetGameStateForObjectID(ObjectID);
		if (StateObject == none)
		{
			continue;
		}
		if (StateObject.bRemoved)
		{
			Batch.RemoveStateObject(ObjectID);
		}
		else
		{
			Batch.ModifyStateObject(StateObject.Class, ObjectID);
		}
	}
	Frames = default.BatchFrames;
	default.InFlightObjects = default.BatchObjects;
	default.BatchObjects.Length = 0;
	default.BatchFrames = 0;
	if (Batch.GetNumGameStateObjects() == 0)
	{
		History.CleanupPendingGameState(Batch);
		return;
	}
	// The batch is submitted here as a frame of its own and that frame is sent. Sending a
	// pending (never submitted) state cut the previous-version link of the newest version of
	// every object in it, here on the sender: GetPreviousVersion returned none from then on
	// (test "sendvar"; a submitted frame sent the same way kept the chain).
	default.bApplyingRemote = true; // not a frame to batch again (OnNewGameState)
	`XCOMGAME.GameRuleset.SubmitGameState(Batch);
	default.bApplyingRemote = false;
	default.LastBatchFrame = History.GetCurrentHistoryIndex();
	// the partner pads its history first, so the merge lands in the batch's frame number,
	// after every frame its versions can name (AlignHistory); it checks our fingerprint after the merge. The orders the
	// batch settles follow: their count, then player and sequence of each.
	Fp = Fingerprint();
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(History.GetCurrentHistoryIndex(), AlignParams);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Fp, AlignParams);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BatchSettles.Length / 2, AlignParams);
	for (i = 0; i < default.BatchSettles.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BatchSettles[i], AlignParams);
	}
	default.InFlightSettles = default.BatchSettles;
	default.BatchSettles.Length = 0;
	`XCOMNETMANAGER.SendRemoteCommand("CoopAlign", AlignParams);
	`XCOMNETMANAGER.SendMergeGameState(History.GetGameStateFromHistory(-1));
	default.bMergeInFlight = true;
	default.MergeAckSlots.Length = 0;
	if (!class'CoopRole'.static.IsGuest())
	{
		default.MergeAckSlots = class'CoopRole'.default.ConnectedSlots;
	}
	default.MergeSentTime = Now();
	RescheduleFlush(); // polls for the ack, then sends what collected meanwhile
	`log("sent batch of" @ Frames @ "frames," @ Batch.GetNumGameStateObjects() @ "objects, fp=" $ Fp
		$ (default.InFlightSettles.Length > 0 ? ", settles " $ class'CoopOptimism'.static.Pairs(default.InFlightSettles) : ""),, 'CoopCampaign');
}

// A "CoopMergeAck" from player Slot. A guest's merge goes only to the host; the host's merge is in flight until every
// guest in MergeAckSlots answered or left.
static function MergeAcked(int Slot)
{
	if (!default.bMergeInFlight)
	{
		return;
	}
	if (default.MergeAckSlots.Length > 0)
	{
		default.MergeAckSlots.RemoveItem(Slot);
		ForgetLeftMergeAcks();
		if (default.MergeAckSlots.Length > 0)
		{
			`log("merge acknowledged by player" @ Slot $ "; waiting for player(s)" @ class'CoopLink'.static.SlotList(default.MergeAckSlots),, 'CoopCampaign');
			return;
		}
	}
	default.bMergeInFlight = false;
}

// Host: a guest that left answers no merge; the merge is acknowledged once the guests left to answer have.
static function ForgetLeftMergeAcks()
{
	local int i;

	if (default.MergeAckSlots.Length == 0)
	{
		return;
	}
	for (i = default.MergeAckSlots.Length - 1; i >= 0; i--)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(default.MergeAckSlots[i]) == INDEX_NONE)
		{
			default.MergeAckSlots.Remove(i, 1);
		}
	}
	if (default.MergeAckSlots.Length == 0)
	{
		default.bMergeInFlight = false;
	}
}

// The holder: every object of the fingerprint's parts (CoopFingerprint) whose hash differs from the snapshot joins the
// batch, and the snapshot takes the new hashes. The batch holds only the objects of frames (OnNewGameState), and the
// base game changes some objects in place, on the version the history holds:
// XComGameState_WorldRegion.AttemptMeetChosen meets a Chosen and completes N_XPFirstChosenLocated on contact with
// the Chosen's region; X2StrategyElement_DefaultMissionSources.RetaliationOnExpire completes that objective;
// XComGameState_CovertAction.StartAction takes the items of its soldiers. Such a change reaches the partner only in
// this batch. A hash can also move with another object (Alien HQ's doom counts its facilities' doom); that object
// goes along unchanged. bSnapshotOnly: the snapshot alone, when the partner has every change (the baton taken after
// the partner's batches, a whole history sent).
static function SweepInPlace(optional bool bSnapshotOnly)
{
	local XComGameStateHistory History;
	local CoopFingerprint Fp;
	local XComGameState_BaseObject StateObject;
	local int i, j, Shift, ID;

	Fp = new class'CoopFingerprint';
	Fp.Parts();
	if (!bSnapshotOnly && default.SweepIDs.Length > 0)
	{
		History = `XCOMHISTORY;
		Shift = 0;
		for (i = 0; i < Fp.ObjectIDs.Length; i++)
		{
			ID = Fp.ObjectIDs[i];
			// the parts keep their order between passes; Shift follows the objects added or removed since the snapshot
			j = i + Shift;
			if (j < 0 || j >= default.SweepIDs.Length || default.SweepIDs[j] != ID)
			{
				j = default.SweepIDs.Find(ID);
				if (j == INDEX_NONE)
				{
					continue; // a new object, in the batch with its frame
				}
				Shift = j - i;
			}
			if (default.SweepHashes[j] == Fp.ObjectHashes[i] || default.BatchObjects.Find(ID) != INDEX_NONE)
			{
				continue;
			}
			default.BatchObjects.AddItem(ID);
			StateObject = History.GetGameStateForObjectID(ID);
			`log("hash changed outside the batch's frames, sent:" @ ID @ StateObject.Class.Name @ StateObject.GetMyTemplateName(),, 'CoopCampaign');
		}
	}
	default.SweepIDs = Fp.ObjectIDs;
	default.SweepHashes = Fp.ObjectHashes;
}

// A merged object version keeps the sender's PreviousHistoryFrameIndex (the history frame
// of its previous version, a private field). Merges are applied into the receiver's current
// frame, so with differing frame counts that index pointed past the end of the receiver's
// history: anything walking back through versions crashed (native lookup on an empty frame
// slot), e.g. the Avenger's Geoscape map item, UIStrategyMapItem.UpdateFromGeoscapeEntity,
// looking up the HQ as of its last update, and GetPreviousVersion (test "baton-objects":
// the client's batch from its frame 231 reached a host whose last frame was 229).
// Before each merge the sender sends the index of its batch frame (FlushBatch); the receiver adds empty
// frames until that is its current frame, so the merge lands right after every frame the
// sender's versions name: a named frame is then never past the end and always before the
// version's own one. Landing in the sender's current frame itself made versions name their
// own frame, and the walk back looped forever (both instances hung, 3 of 3 runs). A frame
// named that holds no version of the object ends the walk (GetPreviousVersion gave none); one that
// holds an earlier merged version continues it to lower frames. A receiver already past the
// target (its own frames without the baton) cannot go back; the rule still holds there.
static function AlignHistory(int Target)
{
	local XComGameStateHistory History;
	local int Added, Before;

	History = `XCOMHISTORY;
	// Only on the Avenger with a strategy ruleset. A guest that reconnected at the main menu got this before
	// the campaign (soak-20261114): with no ruleset the submit added nothing and the loop never ended
	// (the guest hung, 157 million script warnings). The Avenger check comes first: with no world (a template test)
	// `XCOMGAME crashes the engine (GetCurrentWorldInfo).
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none || `XCOMGAME.GameRuleset == none)
	{
		`log("history align for frame" @ Target @ "skipped: not on the Avenger",, 'CoopCampaign');
		return;
	}
	default.bApplyingRemote = true;
	while (History.GetCurrentHistoryIndex() < Target)
	{
		Before = History.GetCurrentHistoryIndex();
		`XCOMGAME.GameRuleset.SubmitGameState(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: align history"));
		if (History.GetCurrentHistoryIndex() <= Before)
		{
			`log("history align stopped at frame" @ Before @ "of" @ Target $ ": a submitted frame was not added",, 'CoopCampaign');
			break;
		}
		Added++;
	}
	default.bApplyingRemote = false;
	default.RemoteFrames += Added;
	default.AlignTarget = Target;
	if (Added > 0 || History.GetCurrentHistoryIndex() > Target)
	{
		`log("history aligned for merge in frame" @ Target @ "added=" $ Added @ "ahead=" $ (History.GetCurrentHistoryIndex() - Target),, 'CoopCampaign');
	}
}

function OnReceiveMergeGameState(XComGameState InGameState)
{
	local string LocalFp;
	local array<byte> Params;
	local int FramesBefore;

	default.AppliedBatch = default.PendingBatch;
	FramesBefore = `XCOMHISTORY.GetNumGameStates();

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMergeAck", Params); // the sender may send its next batch

	if (`XCOMHISTORY.GetCurrentHistoryIndex() != default.AlignTarget)
	{
		`log("merge applied in frame" @ `XCOMHISTORY.GetCurrentHistoryIndex() @ "target=" $ default.AlignTarget,, 'CoopCampaign');
	}
	default.LastRemoteFrameTime = Now();
	if (class'CoopRole'.static.IsHost())
	{
		class'CoopAutosaveMgr'.static.GuestMerged();    // CoopAutosaveMgr.AvengerTick saves it
		if (class'CoopRole'.default.ConnectedSlots.Length > 1)
		{
			NoteGuestBatch(InGameState);
		}
	}
	ApplyClock(InGameState);
	RefreshAvenger(InGameState);
	class'CoopQueuedPopups'.static.KeepOwn(InGameState);
	class'CoopObjectiveRepair'.static.Repair("merge"); // a merge carries objectives but not their listeners
	LocalFp = Fingerprint();
	`log("received merge state, frames now=" $ `XCOMHISTORY.GetNumGameStates()
		@ "objects=" $ InGameState.GetNumGameStateObjects() @ "fp=" $ LocalFp,, 'CoopCampaign');
	if (ExpectedRemoteFp != "")
	{
		`log((ExpectedRemoteFp == LocalFp ? "in sync" : "DESYNC") @ "remote=" $ ExpectedRemoteFp @ "local=" $ LocalFp,, 'CoopCampaign');
		if (ExpectedRemoteFp == LocalFp)
		{
			class'CoopResync'.static.InSync();
		}
		else
		{
			class'CoopResync'.static.Mismatch("fingerprint differs after a batch: remote=" $ ExpectedRemoteFp @ "local=" $ LocalFp);
		}
		ExpectedRemoteFp = "";
	}
	default.RemoteFrames += `XCOMHISTORY.GetNumGameStates() - FramesBefore;    // frames its handling added (the merge lands in the aligned frame)
	class'CoopOptimism'.static.AfterBatch();    // the guest's unsettled orders on top of the host's batch
	class'CoopFollow'.static.Merged(InGameState);
	class'CoopSquadEdit'.static.Merged(InGameState);
	TryAcceptGrant();
}

// Host, 3-4 players: a guest's batch reached only the host. Its objects go on to the other guests once that guest has
// given control away; right away when the host holds control already.
static function NoteGuestBatch(XComGameState InGameState)
{
	local XComGameState_BaseObject StateObject;

	foreach InGameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (default.RelayObjects.Find(StateObject.ObjectID) == INDEX_NONE)
		{
			default.RelayObjects.AddItem(StateObject.ObjectID);
		}
	}
	if (default.bHasBaton)
	{
		RelayGuestBatches();
	}
}

// An answer to player ToSlot's request; Other: the player who answers ("CoopBatonNotMine") or whose request the holder
// answers first ("CoopBatonBusy"); Doing: what the holder does while the request waits ("CoopBatonDeferred",
// CoopActivity.LocalText).
static function AnswerRequest(string Command, int ToSlot, optional int Other = -1, optional string Doing)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ToSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Other, Params);
	if (Doing != "")
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Doing, Params);
	}
	`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int FromSlot, ToSlot, Other, Epoch, MySlot, MaxID, Giver, Kind, SoldierID, Work, Count;
	local string Fp, Why, Doing;
	local bool bForced, bHost;
	local array<byte> Received, Params;
	local array<int> Settles;

	Received = RawParams;    // a command the host passes on goes out as it came
	MySlot = class'CoopRoster'.static.MySlot();
	bHost = class'CoopRole'.static.IsHost();

	if (Command == "CoopAlign")
	{
		default.LastRemoteFrameTime = Now();
		default.PendingBatch = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		ExpectedRemoteFp = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Settles.Length = 0;
		Count = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : 0;
		while (Settles.Length < Count * 2)
		{
			Settles.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams));
		}
		// a guest's own frames come out first: the merge lands on the host's exact state (CoopOptimism)
		class'CoopOptimism'.static.BeforeBatch(default.PendingBatch, Settles);
		AlignHistory(default.PendingBatch);
	}
	else if (Command == "CoopMergeAck")
	{
		MergeAcked(RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : -1);
	}
	else if (Command == "CoopBatonRequest")
	{
		// (asker, kind (REQUEST_ASK...), and from the host passing a guest's request on: the player it expects to hold
		// control; a soldier request then names the soldier and the work, CoopActivity.WorkCode)
		FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		ToSlot = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : -1;
		SoldierID = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : 0;
		Work = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : 0;
		bForced = Kind == REQUEST_TAKE;
		if (FromSlot == MySlot)
		{
			return;    // our own request, passed on by the host to every guest
		}
		if (bHost && !class'CoopRole'.static.LiveGuest(FromSlot))
		{
			`log("baton request of player" @ FromSlot @ "ignored: its connection is not live",, 'CoopCampaign');
			return;
		}
		if (class'CoopSquadLend'.static.Lending() && FromSlot != class'CoopSquadLend'.default.LendTo)
		{
			// the lent guest is the only one control may go to: the host asks it back first, whether it holds control yet
			// or the grant waits for a save or a held batch, and another player asks again after the lend
			AnswerRequest("CoopBatonBusy", FromSlot, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
			`log("baton request of player" @ FromSlot @ "waits: control is lent to player" @ class'CoopSquadLend'.default.LendTo,, 'CoopCampaign');
		}
		else if (default.bHasBaton && default.bGrantRequested && default.RequestFromSlot != FromSlot
			&& (!bForced || default.RequestFromSlot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			&& FromSlot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			// control is promised to another player (a plain request), or to the host, whose take goes first
			AnswerRequest("CoopBatonBusy", FromSlot, default.RequestFromSlot);
			`log("baton request of player" @ FromSlot @ "waits: control goes to player" @ default.RequestFromSlot @ "first",, 'CoopCampaign');
		}
		else if (default.bHasBaton && Kind == REQUEST_SOLDIER && class'CoopSquadLend'.static.Lends(FromSlot, SoldierID))
		{
			class'CoopSquadLend'.static.Lend(FromSlot, SoldierID, Work);
		}
		else if (default.bHasBaton && Kind == REQUEST_SOLDIER && !HolderBusy())
		{
			`log("baton request of player" @ FromSlot @ "for its soldier" @ SoldierID $ ": nothing here needs control, handed over",, 'CoopCampaign');
			GrantBaton(FromSlot, Kind, SoldierID, Work);
		}
		else if (default.bHasBaton && !bForced && FromSlot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			class'CoopBatonPrompt'.static.Ask(FromSlot, Kind, SoldierID, Work);    // the holder decides
		}
		else if (default.bHasBaton)
		{
			if (default.bGrantRequested && default.RequestFromSlot != FromSlot)
			{
				// a forced request goes first: the player it was promised to asks again
				AnswerRequest("CoopBatonBusy", default.RequestFromSlot, FromSlot);
				`log("baton request of player" @ default.RequestFromSlot @ "waits no more: player" @ FromSlot $ "'s goes first",, 'CoopCampaign');
			}
			if (class'CoopEditGate'.static.IsEditing())
			{
				DeferRequest(FromSlot, Kind, SoldierID, Work);    // granted by CoopEditGate when the last edit screen closes
			}
			else
			{
				GrantBaton(FromSlot, Kind, SoldierID, Work);
			}
		}
		else if (bHost && class'CoopRole'.default.ConnectedSlots.Length <= 1 && !default.bGrantPending)
		{
			// nobody holds it (two players: the asker does not, nor do we): the host is the authority, so it
			// takes it and hands it over (two-PC play test 2026-11-19: both sides waited for each other)
			`log("baton request: nobody held it; the host takes it and grants it",, 'CoopCampaign');
			SetBaton(true);
			if (class'CoopEditGate'.static.IsEditing())
			{
				DeferRequest(FromSlot, Kind, SoldierID, Work);
			}
			else
			{
				GrantBaton(FromSlot, Kind, SoldierID, Work);
			}
		}
		else if (bHost && default.HolderSlot != class'XComGameState_CoopCampaign'.const.SLOT_HOST && default.HolderSlot != FromSlot
			&& class'CoopRole'.default.ConnectedSlots.Find(default.HolderSlot) != INDEX_NONE)
		{
			class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FromSlot, Params);
			class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
			class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.HolderSlot, Params);
			if (Kind == REQUEST_SOLDIER)
			{
				class'XComGameStateNetworkManager'.static.AddCommandParam_Int(SoldierID, Params);
				class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Work, Params);
			}
			`XCOMNETMANAGER.SendRemoteCommand("CoopBatonRequest", Params);
			`log("baton request of player" @ FromSlot @ "passed on to player" @ default.HolderSlot,, 'CoopCampaign');
		}
		else if (bHost || FromSlot == class'XComGameState_CoopCampaign'.const.SLOT_HOST || ToSlot == MySlot)
		{
			// crossed a grant in flight, or both sides think the other holds it
			AnswerRequest("CoopBatonNotMine", FromSlot, MySlot);
			`log("baton request ignored: not mine",, 'CoopCampaign');
		}
	}
	else if (Command == "CoopBatonGrant")
	{
		Epoch = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Fp = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		MaxID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (bHost)
		{
			// the giver is the sender's slot: only a connected guest that holds control gives it away
			Giver = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
			if (default.bHasBaton || Giver != default.HolderSlot || !class'CoopRole'.static.LiveGuest(Giver))
			{
				if (default.bHasBaton)
				{
					Why = "this game holds the baton";
				}
				else if (Giver != default.HolderSlot)
				{
					Why = "player" @ default.HolderSlot @ "holds it";
				}
				else
				{
					Why = "its connection is not live";
				}
				`log("baton grant epoch=" $ Epoch @ "from player" @ Giver @ "ignored:" @ Why,, 'CoopCampaign');
				return;
			}
		}
		if (ToSlot != MySlot && !bHost)
		{
			`log("baton grant epoch=" $ Epoch @ "to player" @ ToSlot $ ": not ours",, 'CoopCampaign');
			return;
		}
		default.GrantFp = Fp;
		default.GrantMaxID = MaxID;
		default.GrantAt = class'CoopMissionLoading'.static.ClockSeconds();
		default.GrantTo = ToSlot;
		default.BatonEpoch = Epoch;
		if (ToSlot == MySlot)
		{
			default.bGrantPending = true;
			`log("baton grant received epoch=" $ Epoch @ "fp=" $ default.GrantFp @ "maxID=" $ default.GrantMaxID,, 'CoopCampaign');
		}
		else
		{
			// a guest gives control to another guest: that guest gets it with the giver's batches (TryAcceptGrant)
			default.bPassOnGrant = true;
			`log("baton grant epoch=" $ Epoch @ "to player" @ ToSlot @ "waits for the giver's batches: fp=" $ default.GrantFp
				@ "maxID=" $ default.GrantMaxID,, 'CoopCampaign');
		}
		TryAcceptGrant();
	}
	else if (Command == "CoopBatonDeferred" || Command == "CoopBatonDenied" || Command == "CoopBatonNotMine"
		|| Command == "CoopBatonBusy")
	{
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Other = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (ToSlot != MySlot)
		{
			if (bHost)
			{
				`XCOMNETMANAGER.SendRemoteCommand(Command, Received);    // a guest's answer to another guest
			}
			return;
		}
		if (Command == "CoopBatonDeferred")
		{
			default.bRequestQueued = true;
			Doing = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams) : "";
			`log("baton request queued by partner" $ (Doing != "" ? ":" @ Doing : ""),, 'CoopCampaign');
			class'CoopEditGate'.static.HolderBusyWith(Doing);
		}
		else if (Command == "CoopBatonDenied")
		{
			default.bRequestSent = false;
			default.bRequestQueued = false;
			`log("baton request: the holder said no",, 'CoopCampaign');
			class'CoopEditGate'.static.RequestDenied(class'CoopBatonPanel'.static.HolderName() @ "kept command");
		}
		else if (Command == "CoopBatonBusy")
		{
			default.bRequestSent = false;
			default.bRequestQueued = false;
			`log("baton request: the holder answers player" @ Other $ "'s request first",, 'CoopCampaign');
			class'CoopEditGate'.static.RequestDenied(class'CoopBatonPanel'.static.HolderName() @ "is answering"
				@ class'CoopRoster'.static.DisplayName(Other) $ "'s request. Ask again.");
		}
		else if (bHost && class'CoopRole'.default.ConnectedSlots.Length > 1 && Other != default.HolderSlot
			&& class'CoopRole'.default.ConnectedSlots.Find(default.HolderSlot) != INDEX_NONE)
		{
			// a guest without control answered the host's request; player HolderSlot answers it with its grant
			`log("baton request answered by player" @ Other @ "without control; player" @ default.HolderSlot @ "has it",, 'CoopCampaign');
		}
		else
		{
			default.bRequestSent = false;
			`log("baton request answered: partner does not hold it",, 'CoopCampaign');
			// the host asked and the guest it knew with control does not hold it either: nobody does, the host takes it
			if (bHost && !default.bHasBaton)
			{
				`log("baton: nobody held it; the host takes it",, 'CoopCampaign');
				SetBaton(true);
				`XCOMNETMANAGER.SendRemoteCommand("CoopBatonTaken", Params);
			}
		}
	}
	else if (Command == "CoopBatonTaken")
	{
		HostTookBaton("the host took the baton");
	}
	else if (Command == "CoopBatonAck")
	{
		Epoch = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		`log("baton ack epoch=" $ Epoch,, 'CoopCampaign');
		if (Epoch >= default.GrantUnacked)
		{
			default.GrantUnacked = 0;
		}
		class'CoopSquadLend'.static.Acked();
	}
	else if (Command == "CoopBatonRecall")
	{
		if (class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) == MySlot)
		{
			class'CoopSquadLend'.static.Recalled();
		}
	}
	if (Left(Command, 9) == "CoopBaton")
	{
		class'CoopBatonPanel'.static.RefreshAll();    // a grant on its way, a queued, refused or busy request
	}
}

// A merge state changes the history but not what is already on screen. Rooms whose
// streamed map no longer matches their state are swapped, then the resource bar and the
// facility grid are rebuilt. The swap copies XGBase.QueueRoomSwap (private), the path a
// finished construction takes: the old map is removed only once the new one has loaded.
// RemoveRoom + StreamInRoom, as the GiveFacility cheat does, often left a hole in the room.
static function RefreshAvenger(XComGameState InGameState)
{
	local XGBase Base;
	local XComHQPresentationLayer HQPres;
	local XComGameState_HeadquartersRoom Room;
	local QueuedRoomSwapInfo SwapInfo;
	local string Wanted, Loaded;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return; // not in the strategy layer
	}
	Base = `GAME.GetGeoscape().m_kBase;
	foreach InGameState.IterateByClassType(class'XComGameState_HeadquartersRoom', Room)
	{
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Room.ObjectID));
		Wanted = class'XGBase'.static.GetMapname(Room);
		Loaded = Base.m_arrLvlStreaming[Room.MapIndex] != none ? string(Base.m_arrLvlStreaming[Room.MapIndex].PackageName) : "";
		if (Loaded ~= Wanted)
		{
			continue;
		}
		`log("room" @ Room.MapIndex @ "swap" @ Loaded @ "->" @ Wanted,, 'CoopCampaign');
		if (Loaded != "")
		{
			SwapInfo.RoomIndex = Room.MapIndex;
			SwapInfo.RoomOffset = class'XGBase'.static.GetRoomLocation(Base, Room.MapIndex);
			SwapInfo.RoomToRemove = Loaded;
			SwapInfo.RoomBeingAdded = name(Wanted);
			Base.m_queuedRoomSwaps.AddItem(SwapInfo);
		}
		Base.StreamInRoom(Room.MapIndex, true);
	}

	HQPres = `HQPRES;
	if (HQPres != none)
	{
		if (HQPres.m_kAvengerHUD != none)
		{
			HQPres.m_kAvengerHUD.UpdateResources();
		}
		if (HQPres.m_kFacilityGrid != none)
		{
			HQPres.m_kFacilityGrid.UpdateData();
		}
	}
}

// Summary of the strategy state both players must agree on. Deliberately avoids
// History.GetNextObjectID(): that call allocates an ID, so reading it changes the state.
// The strategy clock lives in memory (X2StrategyGameRuleset.GameTime, XGGeoscape.m_kDateTime)
// and reaches the history only in "Geoscape Pause" frames. A receiver must copy a received
// time into its memory clock, or it keeps the time of its join and, once it holds the baton,
// runs the Geoscape from there and sends the partner back in time (test "clock").
static function ApplyClock(XComGameState InGameState)
{
	local XComGameState_GameTime TimeState;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	foreach InGameState.IterateByClassType(class'XComGameState_GameTime', TimeState)
	{
		`STRATEGYRULES.GameTime = TimeState.CurrentTime;
		`GAME.GetGeoscape().m_kDateTime = TimeState.CurrentTime;
		`EARTH.SetTime(TimeState.CurrentTime);
		`log("clock set to" @ ClockString(),, 'CoopCampaign');
	}
}

// Writes the memory clock into the history when they differ, so the partner gets it.
static function CommitClock()
{
	local XComGameState NewGameState;
	local XComGameState_GameTime TimeState;

	if (XComHeadquartersGame(class'Engine'.static.GetCurrentWorldInfo().Game) == none)
	{
		return;
	}
	TimeState = XComGameState_GameTime(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_GameTime'));
	if (TimeState.CurrentTime == `STRATEGYRULES.GameTime)
	{
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: commit clock");
	TimeState = XComGameState_GameTime(NewGameState.ModifyStateObject(class'XComGameState_GameTime', TimeState.ObjectID));
	TimeState.CurrentTime = `STRATEGYRULES.GameTime;
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

// History clock to the hour.
static function string ClockString()
{
	local XComGameState_GameTime TimeState;

	TimeState = XComGameState_GameTime(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_GameTime', true));
	if (TimeState == none)
	{
		return "t?";
	}
	return "t" $ TimeState.CurrentTime.m_iYear $ "-" $ TimeState.CurrentTime.m_iMonth $ "-" $ TimeState.CurrentTime.m_iDay
		$ "h" $ int(TimeState.CurrentTime.m_fTime / 3600);
}

// The XComHQ summary, then one hash per other part of the campaign (CoopFingerprint).
static function string Fingerprint()
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		return "nohq";
	}
	// the last ObjectIDs show whether objects created on one side got the same IDs on the other
	return ClockString() $ ".sup" $ XComHQ.GetSupplies() $ ".int" $ XComHQ.GetIntel() $ ".all" $ XComHQ.GetAlienAlloys()
		$ ".ele" $ XComHQ.GetEleriumDust() $ ".crew" $ XComHQ.Crew.Length $ "#" $ LastID(XComHQ.Crew)
		$ ".fac" $ XComHQ.Facilities.Length $ "#" $ LastID(XComHQ.Facilities)
		$ ".tech" $ XComHQ.TechsResearched.Length $ "#" $ LastID(XComHQ.TechsResearched)
		$ ".squad" $ XComHQ.Squad.Length $ class'CoopFingerprint'.static.Wide();
}

static function int LastID(const out array<StateObjectReference> Refs)
{
	if (Refs.Length == 0)
	{
		return 0;
	}
	return Refs[Refs.Length - 1].ObjectID;
}
