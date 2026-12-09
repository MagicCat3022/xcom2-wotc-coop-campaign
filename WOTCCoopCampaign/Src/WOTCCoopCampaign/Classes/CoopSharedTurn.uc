//---------------------------------------------------------------------------------------
//  FILE:    CoopSharedTurn.uc
//  PURPOSE: Shared turns (CoopTactical.TurnMode=Shared; CONTRIBUTING "Shared turns"): the players act in one XCOM turn,
//           one action at a time, under a token the host keeps.
//           Host: the queue of requests ("CoopTokenRequest"), the holder, the ready marks ("CoopReady"), the sync after
//           each action (its own partial history, or the relay of a guest's) and the wait until every watching guest has
//           shown it ("CoopShowQuery" / "CoopShown"). A guest that still replays reports its progress
//           ("CoopShowProgress"); the host stops waiting for a guest that showed no progress for ShownWaitSeconds, and
//           for every guest after ShownCapSeconds. It grants the token to the first player in the queue: to itself
//           with a call, to a guest with a hand-over (CoopTacticalRuleset.TurnPhase_CoopLeaseOut, "CoopTokenGrant").
//           Each change goes to the guests as "CoopTokenState" for their status line and their look-only input, and so
//           does the state at the moment a guest starts to watch the mission (CoopDropWait, "CoopWatching").
//           Holder: acts once, then returns the token (a guest: CoopTacticalRuleset.TurnPhase_CoopLeaseReturn,
//           "CoopTokenRelease"). A holder that keeps the token for LeaseLimitSeconds finishes its timed-out
//           visualization actions with their cameras (CoopTacticalRuleset.FinishTimedOutActions): a guest when the host
//           recalls the token ("CoopTokenRecall"), then returns it at its next decision point; the host on its own.
//           The holder's frames go to the watchers while it acts, one send in flight (HostStreamDue, GuestStreamDue). The
//           release (a guest) or the decision point (the host) ends the action and sends the frames not streamed yet.
//           The aliens' turn streams the same way: while the host runs an initiative outside the shared turn (bAlienTurn),
//           it sends the frames of each finished event chain, one send in flight (AlienStreamDue), so the guests show the
//           aliens about when the host does and the XCOM turn's first wait is short.
//           Every machine: an ability its player confirms without the token is refused by the ruleset's submission
//           gate (MayCommit), kept here, and re-issued once the token comes (FirePending). Until then it shows on the
//           map where the player gave it, on every machine (CoopKeptOrder), and the player may cancel it (CancelKept:
//           Escape, a right-click on its soldier, CoopTacticalInput); its request then leaves the host's queue
//           ("CoopTokenWithdraw"), and a grant on its way goes back at once.
//           It stands while no frame came since the confirm but those of kept actions that fired first (the host tells every
//           machine each one's frames: "CoopTokenKept"); any other frame, also a fresh action of the holder, drops it. After
//           such frames it goes out only if none of them holds a state of its soldier or targets or a unit on its path, and
//           the game's Validate passes (KeptCheck); otherwise it is dropped and the player confirms again; when another
//           player waits, the token goes to that player first. A kept action that ends without going out for any other
//           reason (End Turn, the turn's end, a new initiative, the host's queue) is dropped the same way: the player
//           hears the game's negative cue and reads one notice that says why (LoseKept).
//           A plain Object: its state lives in class defaults (config only so the defaults may be written).
//---------------------------------------------------------------------------------------
class CoopSharedTurn extends Object config(CoopCampaign);

const PHASE_FREE = 0;     // nobody acts, and every watching guest has shown the last action
const PHASE_HELD = 1;     // a player holds the token
const PHASE_SYNC = 2;     // host: its frames went to the guests, acks missing
const PHASE_SHOWN = 3;    // host: "CoopShown" answers missing
const PHASE_START = 4;    // host: the shared turn began; its first frames have yet to reach the guests
const PROGRESS_SECONDS = 2;    // guest: how often a replay that has yet to show the asked frames reports its progress
const NOBODY = -1;
const FRAME_TEXT_MAX = 24;    // FramesText: the frames a "picker frames" line names
// What the frames before the grant did to a kept action (KeptChange, KeptCheck)
const KEPT_STANDS = 0;    // nothing it was built on
const KEPT_CHANGED = 1;   // its soldier, or a unit on its path
const KEPT_TARGET = 2;    // a target, or the game's Validate refused an action with a primary target

var config int TokenIdleSeconds;    // a holder who starts no action in this time returns the token
var config int ShownWaitSeconds;    // the longest the host waits for a guest that shows no progress, after an action or the aliens' turn
var config int ShownCapSeconds;     // the longest the host waits for the guests to show an action, progress or not
var config int LeaseLimitSeconds;   // a holder keeps the token this long before its hung visualization is finished

var config bool bInited;
// host
var config bool bTurnActive;        // a shared XCom initiative runs (guests: as the last "CoopTokenState" said)
var config int Holder;              // the slot that holds the token (NOBODY: free)
var config int Phase;
var config int Epoch;               // counts grants; a release names its grant's
var config array<int> Queue;        // slots waiting for the token, in the order their requests came
var config array<int> ReadySlots;   // slots whose player pressed End Turn in this turn
var config int Remaining;           // the players the turn waits for (Waited; guests: as the last "CoopTokenState" said)
var config int SentRemaining;       // host: Remaining as the last "CoopTokenState" said
var config array<int> ShownMissing; // guests whose "CoopShown" for ShowEpoch is missing
var config array<int> SyncAckSlots; // guests whose "CoopHistoryAck" for the last send is missing
var config int ShowEpoch;
var config int ShownSince;
var config array<int> ProgressAt;   // per slot: clock seconds of the guest's last progress in the show wait
var config array<int> ProgressFrame;    // per slot: the frame the guest showed then
var config array<int> ShownStalled; // guests the host stopped waiting for in this show wait
var config int SentFrames;          // the history length of the host's last send to the guests
var config int SyncedFrames;        // the history length every guest acknowledged last
var config bool bShownNeeded;       // an action reached the guests since the last shown wait
var config int ReleasedSlot;        // a guest returned the token; the host takes the turn back after the relay (NOBODY: none)
var config bool bEnding;            // the host asked the game to end the XCOM turn
var config bool bAlienTurn;         // host: an initiative outside the shared turn runs (the aliens', Lost, Chosen, Resistance)
var config int AlienSends;          // host: the sends since bAlienTurn turned on
var config string AlienHold;        // host: why the aliens' frames wait, as LogAlienHold last said ("": no reason logged)
var config bool bDirty;             // the token's state changed in this host tick: the guests hear of it at its end
var config int LeaseOutAt;          // clock seconds of the last grant to a guest
var config int RecalledEpoch;       // the last grant the host recalled
// this machine as the holder
var config int GrantedAt;           // clock seconds of the grant
var config int FramesAtGrant;       // history length as the grant came, before this machine took the turn
var config bool bActed;             // the gate let this machine's player act since the grant
var config bool bLease;             // guest: this machine holds the token
var config int LeaseEpoch;          // guest: the grant it holds
var config string LeaseEnd;         // guest: why it returns the token
var config bool bRecalled;          // guest: the host recalled the token it holds
var config int HangCheckAt;         // clock seconds of this machine's last finish of hung visualization actions
// this machine
var config bool bRequested;         // a request is on its way or queued
var config bool bSeenQueued;        // guest: a "CoopTokenState" named this guest in the queue since its request
var config bool bReady;             // this machine's player pressed End Turn and did not act or ask since
var config int AskedShow;           // guest: the last "CoopShowQuery"
var config int AnsweredShow;
var config int ProgressSentAt;      // guest: clock seconds of its last "CoopShowProgress"
var config bool bLookOnly;          // watcher: the active-unit input is on for looking
var config int PickerFrames;        // watcher: the open picker stays while the history holds no more frames than this (the frames that
                                    // arrived since it opened were judged a plain move); 0: it stays through none
var config bool bPickerHold;        // host: the grant to a guest keeps the open picker, so the replay's start leaves its input as it is
var config string KnownQueue, KnownReady;   // guest: as the last "CoopTokenState" said (slot lists)
// the action this machine's player confirmed without the token (the context itself: CoopTacticalRuleset.PendingContext)
var config bool bPending;
var config int PendingAbility, PendingSource, PendingTarget;
var config int PendingFrames;       // the history length when the player confirmed it
var config int StreamedFrames;      // guest holder: the history length of its last send to the host while it acted
var config bool bFiredKept;         // this machine's last action came from a kept action the gate let through
var config bool bFiring;            // FirePending is submitting a kept action (the gate then sets bFiredKept)
var config bool bGiveBack;          // this machine's player has nothing to do with the token: its kept action was cancelled, or
                                    // dropped while another player waits; it gives a token it holds back at its next decision point
var config string GiveBackWhy;
// the frames of kept actions that fired, in the order they ended (every machine: the host sends each as "CoopTokenKept")
var config array<int> KeptFrom, KeptTo;     // an action's frames are history lengths From up to To
var config bool bReleasedKept;      // host: the guest that returned the token fired a kept action
var config int LeaseFrom;           // host: the history length when the token went to a guest

// The words under the turn counter's "SHARED TURN", all of it in Localization\WOTCCoopCampaign.int ([CoopSharedTurn]): %NAME
// is a player's name. They are short: the counter's sub-label holds about 22 characters.
var localized string m_strNotReady, m_strYouAct, m_strActs, m_strActsNext, m_strNext, m_strOrderWaits, m_strLostContact,
	m_strWaitFor, m_strWaitPlayers;
// The notice of a kept action that ends without going out, when the game has no words for why
// (Localization\WOTCCoopCampaign.int, [CoopSharedTurn]): End Turn, the turn's end or a new initiative, a change it was not
// built on.
var localized string m_strOrderEndTurn, m_strOrderLost, m_strOrderChanged;

static function Init()
{
	local CoopSharedTurn Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Reset();
	Listener = new class'CoopSharedTurn';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
	class'CoopKeptOrder'.static.Init();
}

// Nothing held, asked, kept or awaited: a new map, or a test.
static function Reset()
{
	default.bTurnActive = false;
	default.bAlienTurn = false;
	default.AlienSends = 0;
	default.AlienHold = "";
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	default.Queue.Length = 0;
	default.ReadySlots.Length = 0;
	default.Remaining = 0;
	default.SentRemaining = 0;
	default.ShownMissing.Length = 0;
	default.SyncAckSlots.Length = 0;
	default.SentFrames = 0;
	default.SyncedFrames = 0;
	default.bActed = false;
	default.bShownNeeded = false;
	default.ReleasedSlot = NOBODY;
	default.bEnding = false;
	default.bLease = false;
	default.bRequested = false;
	default.bSeenQueued = false;
	default.bReady = false;
	default.AskedShow = 0;
	default.AnsweredShow = 0;
	default.ShownStalled.Length = 0;
	default.bRecalled = false;
	default.bLookOnly = false;
	default.PickerFrames = 0;
	default.bPickerHold = false;
	default.KnownQueue = "";
	default.KnownReady = "";
	default.bPending = false;
	default.bGiveBack = false;
	default.GiveBackWhy = "";
	default.StreamedFrames = 0;
	default.bFiredKept = false;
	default.bFiring = false;
	default.bReleasedKept = false;
	default.LeaseFrom = 0;
	default.KeptFrom.Length = 0;
	default.KeptTo.Length = 0;
	class'CoopTacticalNet'.default.bRelayDeferred = false;
	class'CoopKeptOrder'.static.ForgetAll("a new map");
}

static function int Now()
{
	return class'CoopMissionLoading'.static.ClockSeconds();
}

static function int Frames()
{
	return `XCOMHISTORY.GetNumGameStates();
}

static function CoopTacticalRuleset Rules()
{
	return class'CoopSession'.static.InTactical() ? CoopTacticalRuleset(`TACTICALRULES) : none;
}

// The player who moves a soldier: its owner (the host while that guest does not play, CoopRole.ControllerOf), the host
// for a unit without an owner.
static function int ControllerOfUnit(XComGameState_Unit Unit)
{
	local int UnitOwner;

	UnitOwner = class'CoopOwnership'.static.OwnerOf(Unit);
	if (UnitOwner == class'CoopOwnership'.const.NO_OWNER)
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return class'CoopRole'.static.ControllerOf(UnitOwner);
}

// This machine holds the token and runs the rules.
static function bool LocalHolds(CoopTacticalRuleset R)
{
	if (R == none || !R.IsInState('TurnPhase_UnitActions'))
	{
		return false;
	}
	if (class'CoopRole'.static.IsHost())
	{
		return default.Holder == class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return default.bLease;
}

// The players of the shared turn: the host and every connected guest.
static function array<int> Players()
{
	local array<int> Slots;
	local int Slot;

	Slots.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (Slots.Find(Slot) == INDEX_NONE)
		{
			Slots.AddItem(Slot);
		}
	}
	return Slots;
}

// ------------------------------------------------------------------------------------------------------------------
// Host: the queue (no ruleset needed)
// ------------------------------------------------------------------------------------------------------------------

// A player asks for the token. Returns true when the request joins the queue.
static function bool TakeRequest(int Slot)
{
	if (!default.bTurnActive)
	{
		`log("shared turn: player" @ Slot @ "asks for the token outside a shared turn: refused",, 'CoopShared');
		return false;
	}
	if (default.Queue.Find(Slot) != INDEX_NONE || (default.Holder == Slot && default.ReleasedSlot != Slot))
	{
		`log("shared turn: player" @ Slot @ "already holds or waits for the token",, 'CoopShared');
		return true;
	}
	default.Queue.AddItem(Slot);
	`log("shared turn: player" @ Slot @ "asks for the token (queue:" @ SlotList(default.Queue) $ ")",, 'CoopShared');
	return true;
}

// The first player in the queue who can take the token now: the host, or a guest that watches the mission. A guest
// that does not watch (it left, or loads the mission again) leaves the queue. NOBODY when nobody waits.
static function int PopNext()
{
	local int Slot;

	while (default.Queue.Length > 0)
	{
		Slot = default.Queue[0];
		default.Queue.Remove(0, 1);
		if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST || class'CoopDropWait'.static.IsReady(Slot))
		{
			return Slot;
		}
		`log("shared turn: player" @ Slot @ "does not watch the mission: its request is dropped",, 'CoopShared');
		SendSlotCommand("CoopTokenRefused", Slot);
	}
	return NOBODY;
}

// A guest is gone. Returns true when it held the token.
static function bool DropSlot(int Slot)
{
	default.Queue.RemoveItem(Slot);
	default.ReadySlots.RemoveItem(Slot);
	default.ShownMissing.RemoveItem(Slot);
	default.SyncAckSlots.RemoveItem(Slot);
	if (default.ReleasedSlot == Slot)
	{
		default.ReleasedSlot = NOBODY;
	}
	return default.Holder == Slot;
}

// A player presses End Turn: ready, and out of the queue.
static function MarkReady(int Slot)
{
	if (!default.bTurnActive)
	{
		return;
	}
	default.Queue.RemoveItem(Slot);
	if (default.ReadySlots.Find(Slot) == INDEX_NONE)
	{
		default.ReadySlots.AddItem(Slot);
	}
	`log("shared turn: player" @ Slot @ "is ready (ready:" @ SlotList(default.ReadySlots) $ ")",, 'CoopShared');
}

static function string SlotList(array<int> Slots)
{
	local string Out;
	local int Slot;

	foreach Slots(Slot)
	{
		Out $= (Out == "" ? "" : ",") $ Slot;
	}
	return "[" $ Out $ "]";
}

// ------------------------------------------------------------------------------------------------------------------
// Host: the turn
// ------------------------------------------------------------------------------------------------------------------

// CoopTacticalRuleset: the host begins an initiative entry. A shared turn runs while the entry is an XCom group with
// members.
static function OnInitiativeBegun(XComGameState_BaseObject Entry)
{
	local XComGameState_AIGroup Group;

	Group = XComGameState_AIGroup(Entry);
	if (Group != none && Group.TeamName == eTeam_XCom && Group.m_arrMembers.Length > 0)
	{
		if (default.bAlienTurn)
		{
			`log("shared turn: the aliens' turn went out in" @ default.AlienSends @ "sends while it ran",, 'CoopShared');
			default.bAlienTurn = false;
			default.AlienHold = "";
		}
		default.bTurnActive = true;
		default.Holder = NOBODY;
		default.Phase = PHASE_START;
		RefuseQueued("the turn began again");
		default.Queue.Length = 0;
		default.KeptFrom.Length = 0;
		default.KeptTo.Length = 0;
		EndLocalRequest("the turn began again");
		default.bGiveBack = false;
		default.ReadySlots.Length = 0;
		default.bReady = false;
		default.ShownMissing.Length = 0;
		default.ReleasedSlot = NOBODY;
		default.bEnding = false;
		`log("shared turn begins: initiative" @ Group.ObjectID @ "with" @ Group.m_arrMembers.Length @ "units",, 'CoopShared');
		Broadcast();
		return;
	}
	if (default.bTurnActive)
	{
		default.bTurnActive = false;
		default.Holder = NOBODY;
		default.Queue.Length = 0;
		EndLocalRequest("the shared turn ended");
		default.bGiveBack = false;
		class'CoopKeptOrder'.static.ForgetAll("the shared turn ended");
		`log("shared turn ends",, 'CoopShared');
		Broadcast();
	}
	// every initiative outside the shared turn is the aliens' turn to the guests: its frames stream (AlienStreamDue)
	if (!default.bAlienTurn)
	{
		default.bAlienTurn = true;
		default.AlienSends = 0;
		default.AlienHold = "";
	}
}

// Host: the queue empties while the shared turn goes on (Why): every guest in it hears that its request ended
// ("CoopTokenRefused"), so its kept action ends with a notice. A request still on its way joins the new queue.
static function RefuseQueued(string Why)
{
	local int Slot;

	foreach default.Queue(Slot)
	{
		if (Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			`log("shared turn: request of player" @ Slot @ "ends (" $ Why $ ")",, 'CoopShared');
			SendSlotCommand("CoopTokenRefused", Slot);
		}
	}
}

// The host's player takes the token.
static function GrantLocal()
{
	default.Holder = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	default.Phase = PHASE_HELD;
	default.Epoch++;
	default.GrantedAt = Now();
	default.FramesAtGrant = Frames();
	default.bActed = false;
	default.bFiredKept = false;
	default.bReady = false;
	default.ReadySlots.RemoveItem(default.Holder);
	default.bRequested = false;
	`log("shared turn: token granted to player 0 (grant" @ default.Epoch $ ")",, 'CoopShared');
	Broadcast();
}

// The host's player gives the token back (inside HostTick, which tells the guests). An action its player confirmed
// after acting asks for the token again.
static function ReleaseLocal(string Why)
{
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	default.bDirty = true;
	default.bGiveBack = false;
	if (default.bFiredKept)
	{
		AnnounceKept(class'XComGameState_CoopCampaign'.const.SLOT_HOST, default.FramesAtGrant, Frames());
	}
	`log("shared turn: player 0 returns the token (" $ Why $ ")",, 'CoopShared');
	if (default.bPending)
	{
		RequestToken();
	}
}

// CoopTacticalRuleset.SharedTick, host, while it runs the shared initiative (TurnPhase_UnitActions). The guests hear of
// the token's state once per tick.
static function HostTick(CoopTacticalRuleset R)
{
	if (default.Holder == class'XComGameState_CoopCampaign'.const.SLOT_HOST
		&& class'CoopDropWait'.static.Since(default.GrantedAt) >= default.LeaseLimitSeconds)
	{
		FinishHungVisualization("the host held the token for" @ class'CoopDropWait'.static.Since(default.GrantedAt) @ "s");
	}
	HostStep(R);
	if (default.bDirty)
	{
		default.bDirty = false;
		Broadcast();
	}
}

// Once per second while this machine's visualizer is busy: every visualization action that ran past its time-out
// ("detected a time out, which will likely result in a hang") is finished, with its cameras
// (CoopTacticalRuleset.FinishTimedOutActions). An action that waits for the player (the hacking screen's) never times
// out and keeps running.
static function FinishHungVisualization(string Why)
{
	local string Names;
	local int Count;

	if (!class'XComGameStateVisualizationMgr'.static.VisualizerBusy() || default.HangCheckAt == Now())
	{
		return;
	}
	default.HangCheckAt = Now();
	Count = class'CoopTacticalRuleset'.static.FinishTimedOutActions(Why, Names);
	if (Count > 0)
	{
		`log("shared turn:" @ Why $ ": finished" @ Count @ "timed-out visualization action(s):" $ Names,, 'CoopShared');
	}
}

static function HostStep(CoopTacticalRuleset R)
{
	local string Why;
	local int Next;

	if (HostStreamDue(Frames(), R.SubmittingNow()))
	{
		default.SentFrames = Frames();
		default.SyncAckSlots = class'CoopRole'.default.ConnectedSlots;
		`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
		class'CoopHistoryPacer'.static.TakeOver(true);
		`log("shared turn: streamed frames up to" @ (default.SentFrames - 1) @ "to" @ default.SyncAckSlots.Length @ "guests",, 'CoopShared');
	}
	if (AlienStreamDue(Frames(), R.SubmittingNow()))
	{
		default.SentFrames = Frames();
		default.SyncAckSlots = class'CoopRole'.default.ConnectedSlots;
		default.AlienSends++;
		default.AlienHold = "";
		`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
		class'CoopHistoryPacer'.static.TakeOver(true);
		`log("shared turn: streamed the aliens' frames up to" @ (default.SentFrames - 1) @ "to" @ default.SyncAckSlots.Length @ "guests",, 'CoopShared');
	}
	else if (default.bAlienTurn)
	{
		LogAlienHold(Frames(), R.SubmittingNow());
	}
	if (!default.bTurnActive || !R.AtDecisionPoint())
	{
		return;    // an action, what it set off and their visualization still run
	}
	if (Waited() != default.SentRemaining)
	{
		Broadcast();    // the guests' counters follow a soldier that spent its last action
	}
	if (default.Holder == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		if (default.bPending && !default.bActed)
		{
			FirePending(R);
			return;
		}
		Why = ReturnReason(default.Holder);
		if (Why == "")
		{
			return;
		}
		ReleaseLocal(Why);
	}
	if (default.Holder != NOBODY)
	{
		return;
	}
	if ((default.Phase == PHASE_FREE || default.Phase == PHASE_START) && Frames() > default.SyncedFrames)
	{
		if (class'CoopRole'.default.ConnectedSlots.Length == 0)
		{
			default.SyncedFrames = Frames();
		}
		else if (default.SyncAckSlots.Length > 0 && default.SentFrames > default.SyncedFrames)
		{
			default.Phase = PHASE_SYNC;    // a streamed send still waits for its acknowledgements
			default.bDirty = true;
			return;
		}
		else if (default.SentFrames == Frames())
		{
			default.SyncedFrames = default.SentFrames;
			`log("shared turn: every frame up to" @ (default.SentFrames - 1) @ "went out streamed",, 'CoopShared');
			StartShown();
			return;
		}
		else if (MaySync())
		{
			StartSync(R);
			return;
		}
		else
		{
			// a guest loads the mission (it gets the whole history): the host's player may act meanwhile
			if (default.Queue.Length > 0 && default.Queue[0] == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			{
				default.Queue.Remove(0, 1);
				GrantLocal();
			}
			return;
		}
	}
	if (default.Phase == PHASE_START)
	{
		default.Phase = PHASE_FREE;
		default.bDirty = true;
	}
	if (default.Phase == PHASE_SYNC)
	{
		if (default.SyncAckSlots.Length > 0)
		{
			return;
		}
		default.SyncedFrames = default.SentFrames;
		if (Frames() > default.SentFrames && MaySync())
		{
			StartSync(R);    // the frames after the last streamed send
			return;
		}
		StartShown();
		return;
	}
	if (ShowWaitDue())
	{
		StartShown();
		return;
	}
	if (default.Phase == PHASE_SHOWN && !ShowWaitOver())
	{
		return;
	}
	if (default.Phase == PHASE_SHOWN)
	{
		if (default.ShownStalled.Length == 0)
		{
			`log("shared turn: every watching guest has shown frames up to" @ (default.SyncedFrames - 1) @ "after"
				@ class'CoopDropWait'.static.Since(default.ShownSince) @ "s",, 'CoopShared');
		}
		default.ShownMissing.Length = 0;
		default.Phase = PHASE_FREE;
		default.bDirty = true;
	}
	if (GrantWaits())
	{
		return;
	}
	Next = PopNext();
	if (Next == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		GrantLocal();
	}
	else if (Next != NOBODY)
	{
		default.Holder = Next;
		default.Phase = PHASE_HELD;
		default.Epoch++;
		default.ReadySlots.RemoveItem(Next);
		default.bDirty = true;
		default.LeaseOutAt = Now();
		default.LeaseFrom = Frames();
		default.bReleasedKept = false;
		`log("shared turn: token granted to player" @ Next @ "(grant" @ default.Epoch $ ")",, 'CoopShared');
		R.LeaseOut(Next, default.Epoch);
	}
	else if (!default.bEnding && AllReady())
	{
		default.bEnding = true;
		LogAway();
		`log("shared turn: every player is ready: the host ends the XCOM turn",, 'CoopShared');
		CoopTacticalController(R.GetALocalPlayerController()).EndSharedTurn();
	}
}

// Host: the show wait starts once the relay of a guest's frames is out and acknowledged, so the guests show the frames
// they got from it.
static function bool ShowWaitDue()
{
	return default.Phase == PHASE_FREE && default.bShownNeeded && !class'CoopTacticalNet'.static.RelayInFlight();
}

// Host, before the next grant: the guests lack frames, or the relay of a guest's frames to them is queued or not yet
// acknowledged.
static function bool GrantWaits()
{
	return (Frames() > default.SyncedFrames && class'CoopRole'.default.ConnectedSlots.Length > 0)
		|| class'CoopTacticalNet'.static.RelayInFlight();
}

// A guest holds the token and has not returned it.
static function bool GuestActs()
{
	return default.bTurnActive && default.Holder > 0 && default.ReleasedSlot != default.Holder;
}

// Host, its own action: the frames go to the guests while the action is submitted and shown here, one send in flight.
static function bool HostStreamDue(int FrameCount, bool bSubmitting)
{
	return default.bTurnActive && default.Holder == class'XComGameState_CoopCampaign'.const.SLOT_HOST
		&& default.Phase == PHASE_HELD && default.bActed && FrameCount > Max(default.SentFrames, default.SyncedFrames)
		&& default.SyncAckSlots.Length == 0 && class'CoopRole'.default.ConnectedSlots.Length > 0 && !bSubmitting && MaySync();
}

// Host, the aliens' turn: the frames of each finished event chain go to the guests while the aliens act, one send in
// flight. !bSubmitting: the AI submits its abilities latently, and an action's chain (interrupts, reaction fire) is whole
// in the history once nothing is being built or submitted, so a send never splits one. MaySync: every guest holds the
// same base the partial history is a delta against.
static function bool AlienStreamDue(int FrameCount, bool bSubmitting)
{
	return default.bAlienTurn && !default.bTurnActive && FrameCount > Max(default.SentFrames, default.SyncedFrames)
		&& default.SyncAckSlots.Length == 0 && class'CoopRole'.default.ConnectedSlots.Length > 0 && !bSubmitting && MaySync();
}

// Host, the aliens' turn: frames are due but only MaySync keeps them, or no guest is connected while the host waits for
// one that dropped (CoopDropWait). The reason is logged once, when the hold begins or its reason changes. The wait for
// an acknowledgement and for a chain to end logs nothing, and neither does a host with no guest and none awaited.
static function LogAlienHold(int FrameCount, bool bSubmitting)
{
	local string Reason;
	local int Slot;

	if (FrameCount <= Max(default.SentFrames, default.SyncedFrames) || default.SyncAckSlots.Length > 0 || bSubmitting)
	{
		return;
	}
	if (class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		if (class'CoopDropWait'.static.AnyAwaited())
		{
			Reason = "away";
			if (default.AlienHold != Reason)
			{
				`log("shared turn: the aliens' frames wait until a guest that dropped is back: no guest is connected",, 'CoopShared');
			}
		}
	}
	else if (class'CoopTacticalNet'.default.MissionAckSlots.Length > 0)
	{
		Reason = "mission" $ SlotList(class'CoopTacticalNet'.default.MissionAckSlots);
		if (default.AlienHold != Reason)
		{
			`log("shared turn: the aliens' frames wait for the mission history's acknowledgement from players"
				@ SlotList(class'CoopTacticalNet'.default.MissionAckSlots),, 'CoopShared');
		}
	}
	else if (class'CoopTacticalNet'.default.HeldSend != "")
	{
		Reason = "held";
		if (default.AlienHold != Reason)
		{
			`log("shared turn: the aliens' frames wait for a whole history held for a join",, 'CoopShared');
		}
	}
	else if (class'CoopTacticalNet'.static.RelayInFlight())
	{
		Reason = "relay";
		if (default.AlienHold != Reason)
		{
			`log("shared turn: the aliens' frames wait for the relay of a guest's frames",, 'CoopShared');
		}
	}
	else
	{
		foreach class'CoopRole'.default.ConnectedSlots(Slot)
		{
			if (!class'CoopDropWait'.static.HasMission(Slot))
			{
				Reason = "player" $ Slot;
				if (default.AlienHold != Reason)
				{
					`log("shared turn: the aliens' frames wait until player" @ Slot @ "holds the mission",, 'CoopShared');
				}
				break;
			}
		}
	}
	default.AlienHold = Reason;
}

// The host sends frames only while every connected guest holds the mission and no whole history goes out.
static function bool MaySync()
{
	local int Slot;

	if (class'CoopTacticalNet'.default.MissionAckSlots.Length > 0 || class'CoopTacticalNet'.default.HeldSend != ""
		|| class'CoopTacticalNet'.static.RelayInFlight())
	{
		return false;
	}
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (!class'CoopDropWait'.static.HasMission(Slot))
		{
			return false;
		}
	}
	return true;
}

static function StartSync(CoopTacticalRuleset R)
{
	default.Phase = PHASE_SYNC;
	default.bDirty = true;
	default.SentFrames = Frames();
	default.SyncAckSlots = class'CoopRole'.default.ConnectedSlots;
	`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	class'CoopHistoryPacer'.static.TakeOver(true);
	`log("shared turn: frames up to" @ (default.SentFrames - 1) @ "sent to" @ default.SyncAckSlots.Length @ "guests",, 'CoopShared');
}

// "CoopHistoryAck" from guest Slot (CoopTacticalRuleset.OnHistoryAck), host.
static function TakeSyncAck(int Slot)
{
	default.SyncAckSlots.RemoveItem(Slot);
}

// The host's player may take the free token with an action: nobody holds it or waits for it, and every guest has and
// shows every frame.
static function bool FreeForHost(CoopTacticalRuleset R)
{
	return class'CoopRole'.static.IsHost() && default.bTurnActive && default.Holder == NOBODY && default.Phase == PHASE_FREE
		&& default.Queue.Length == 0 && !default.bShownNeeded && R.AtDecisionPoint()
		&& (class'CoopRole'.default.ConnectedSlots.Length == 0 || Frames() <= default.SyncedFrames);
}

static function StartShown()
{
	local int Slot;

	default.bShownNeeded = false;
	default.ShowEpoch++;
	default.ShownMissing.Length = 0;
	default.ShownStalled.Length = 0;
	default.ProgressAt.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	default.ProgressFrame.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (class'CoopDropWait'.static.IsReady(Slot))
		{
			default.ShownMissing.AddItem(Slot);
			default.ProgressAt[Slot] = Now();
			default.ProgressFrame[Slot] = -1;
		}
	}
	if (default.ShownMissing.Length == 0)
	{
		default.Phase = PHASE_FREE;
		default.bDirty = true;
		return;
	}
	default.Phase = PHASE_SHOWN;
	default.bDirty = true;
	default.ShownSince = Now();
	SendSlotCommand("CoopShowQuery", default.ShowEpoch);
}

// Host, in the show wait: true once no watching guest is missing. A guest that showed no progress for ShownWaitSeconds
// leaves the wait, and so does every guest after ShownCapSeconds.
static function bool ShowWaitOver()
{
	local array<int> Stalled;
	local int Slot, Waited;

	Waited = class'CoopDropWait'.static.Since(default.ShownSince);
	foreach default.ShownMissing(Slot)
	{
		if (Waited >= default.ShownCapSeconds || class'CoopDropWait'.static.Since(default.ProgressAt[Slot]) >= default.ShownWaitSeconds)
		{
			Stalled.AddItem(Slot);
		}
	}
	if (Stalled.Length > 0)
	{
		`log("shared turn: stopped waiting after" @ Waited @ "s for players" @ SlotList(Stalled) @ "to show frames up to"
			@ (default.SyncedFrames - 1) @ (Waited >= default.ShownCapSeconds ? "(the limit of" @ default.ShownCapSeconds @ "s)"
			: "(no progress for" @ default.ShownWaitSeconds @ "s)"),, 'CoopShared');
	}
	foreach Stalled(Slot)
	{
		default.ShownMissing.RemoveItem(Slot);
		default.ShownStalled.AddItem(Slot);
	}
	return default.ShownMissing.Length == 0;
}

// "CoopShowProgress"(slot, query, frame, hung) from a guest that still replays, host. Progress is a frame shown since
// the last report, or a replay whose running visualization actions are within their time-outs.
static function TakeProgress(int Slot, int Query, int Frame, bool bHung)
{
	if (Query != default.ShowEpoch || default.ShownMissing.Find(Slot) == INDEX_NONE)
	{
		return;
	}
	if (!bHung || Frame > default.ProgressFrame[Slot])
	{
		default.ProgressAt[Slot] = Now();
	}
	default.ProgressFrame[Slot] = Max(Frame, default.ProgressFrame[Slot]);
}

// CoopTacticalRuleset.SharedTick, host, while it watches a guest that holds the token: the guest's release takes the turn
// back once the guests have the relayed frames. A guest that keeps the token for LeaseLimitSeconds is asked to return it.
static function HostWatchTick(CoopTacticalRuleset R)
{
	local array<byte> Params;

	if (default.Holder > 0 && default.Holder == R.WatchingSlot && default.ReleasedSlot == NOBODY && default.RecalledEpoch != default.Epoch
		&& class'CoopDropWait'.static.Since(default.LeaseOutAt) >= default.LeaseLimitSeconds)
	{
		default.RecalledEpoch = default.Epoch;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Holder, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Epoch, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopTokenRecall", Params);
		`log("shared turn: player" @ default.Holder @ "held the token for" @ class'CoopDropWait'.static.Since(default.LeaseOutAt)
			@ "s: the host recalls it (grant" @ default.Epoch $ ")",, 'CoopShared');
	}
	if (default.ReleasedSlot == NOBODY || class'CoopTacticalNet'.static.RelayInFlight())
	{
		return;
	}
	`log("shared turn: player" @ default.ReleasedSlot @ "returned the token; the host runs the turn again",, 'CoopShared');
	TakeBack(R, "player" @ default.ReleasedSlot @ "returned the token");
}

static function TakeBack(CoopTacticalRuleset R, string Why)
{
	AnnounceReleased(default.ReleasedSlot, Frames());
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	default.ReleasedSlot = NOBODY;
	default.SyncedFrames = Frames();
	default.bShownNeeded = true;
	class'CoopTacticalNet'.static.ReleaseRelay();
	Broadcast();
	R.TakeLeaseBack(Why);
}

// Every player of the shared turn is ready: they pressed End Turn, none of the soldiers they move can act, or they are
// away (Waited).
static function bool AllReady()
{
	return Waited() == 0;
}

// Host, as the XCOM turn ends: the guests whose drop or launch wait runs, which counted as ready. Their soldiers held
// position, and nobody took them.
static function LogAway()
{
	local string Away;
	local int Slot;

	for (Slot = 1; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopDropWait'.static.IsAwaited(Slot))
		{
			Away $= (Away == "" ? "" : ", ") $ Slot;
		}
	}
	if (Away != "")
	{
		`log("shared turn: player" @ Away @ "is away: counted as ready, its soldiers hold position for it",, 'CoopShared');
	}
}

// Host: the players the shared turn waits for: each player who has not pressed End Turn and has a soldier that can act.
// A guest whose drop or launch wait runs (CoopDropWait) counts as ready: its soldiers hold position, nobody takes them
// and no timer runs, so the others may end the turn. Once it watches the mission again it plays on with its soldiers,
// in this turn or the next (the user's rule, 2026-12-07).
static function int Waited()
{
	local array<int> Slots;
	local int Slot, Count;

	Slots = Players();
	foreach Slots(Slot)
	{
		if (!class'CoopDropWait'.static.IsAwaited(Slot) && default.ReadySlots.Find(Slot) == INDEX_NONE && HasActions(Slot))
		{
			Count++;
		}
	}
	return Count;
}

// The players the shared turn waits for, for the counter on the mission HUD: the host counts them; a guest has the
// host's count from its last "CoopTokenState".
static function int StillToFinish()
{
	return class'CoopRole'.static.IsHost() ? Waited() : default.Remaining;
}

// One of the XCom soldiers the player moves can act.
static function bool HasActions(int Slot)
{
	local XComGameState_Unit Unit;
	local GameRulesCache_Unit Cache;
	local X2TacticalGameRuleset R;

	R = `TACTICALRULES;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive() || Unit.bRemovedFromPlay || ControllerOfUnit(Unit) != Slot)
		{
			continue;
		}
		if (R.GetGameRulesCache_Unit(Unit.GetReference(), Cache) && Cache.bAnyActionsAvailable)
		{
			return true;
		}
	}
	return false;
}

// CoopTacticalRuleset.OnGuestDisconnected, host.
static function OnGuestGone(CoopTacticalRuleset R, int Slot)
{
	local bool bHeld;

	bHeld = DropSlot(Slot);
	`log("shared turn: player" @ Slot @ "left" $ (bHeld ? " holding the token" : ""),, 'CoopShared');
	class'CoopKeptOrder'.static.PlayerGone(Slot);
	if (bHeld && R.IsInState('PerformingReplay') && R.WatchingSlot == Slot)
	{
		TakeBack(R, "player" @ Slot @ "left holding the token");
		return;
	}
	if (bHeld && R.IsInState('TurnPhase_CoopLeaseOut'))
	{
		default.Holder = NOBODY;
		default.Phase = PHASE_FREE;
	}
	Broadcast();
}

// CoopTacticalRuleset.TurnPhase_CoopLeaseOut: the guest the token went to left before the grant went out.
static function GrantFailed(int Slot)
{
	`log("shared turn: player" @ Slot @ "left before its grant: the token is free",, 'CoopShared');
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	Broadcast();
}

// "CoopTokenState"(active, holder, phase, queue..., ready..., waited-for count) to every guest.
static function Broadcast()
{
	local array<byte> Params;
	local int Slot;

	if (!class'CoopRole'.static.IsHost() || !`XCOMNETMANAGER.HasConnections())
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.bTurnActive ? 1 : 0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Holder, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Phase, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.Queue.Length, Params);
	foreach default.Queue(Slot)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.ReadySlots.Length, Params);
	foreach default.ReadySlots(Slot)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	}
	default.SentRemaining = default.bTurnActive ? Waited() : 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.SentRemaining, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTokenState", Params);
}

static function SendSlotCommand(string Command, int Value)
{
	local array<byte> Params;

	if (!`XCOMNETMANAGER.HasConnections())
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
	`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
}

// TurnPhase_CoopLeaseOut: the guest has every frame and the kismet state; it takes the turn on this.
static function SendGrant(int Slot, int InitiativeID, int Index, int GrantEpoch)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(InitiativeID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(GrantEpoch, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTokenGrant", Params);
}

// ------------------------------------------------------------------------------------------------------------------
// Guest
// ------------------------------------------------------------------------------------------------------------------

// Guest holder, its own action: the frames go to the host while the action is submitted and shown here, one send in flight.
static function bool GuestStreamDue(int FrameCount, int AcksMissing, bool bSubmitting)
{
	return default.bLease && default.bActed && !default.bRecalled && AcksMissing == 0 && !bSubmitting
		&& FrameCount > Max(default.FramesAtGrant, default.StreamedFrames);
}

// CoopTacticalRuleset.SharedTick, guest, while it holds the token (TurnPhase_UnitActions). A recalled token goes back at
// the next decision point; until then the hung visualization actions that keep the holder from it are finished.
static function HolderTick(CoopTacticalRuleset R)
{
	local string Why;
	local int Pieces;

	Pieces = `XCOMNETMANAGER.OutGameData.Length;
	if (GuestStreamDue(Frames(), R.AcksNeeded, R.SubmittingNow()) && class'CoopTacticalNet'.static.SendTurnFrames(""))
	{
		Pieces = `XCOMNETMANAGER.OutGameData.Length - Pieces;
		default.StreamedFrames = Frames();
		R.AcksNeeded = 1;
		class'CoopHistoryPacer'.static.TakeOver(true);
		`log("shared turn: streamed frames up to" @ (default.StreamedFrames - 1) @ "to the host," @ Pieces @ "pieces",, 'CoopShared');
	}
	if (default.bLease && default.bRecalled)
	{
		FinishHungVisualization("the host recalled the token");
	}
	if (!default.bLease || !R.AtDecisionPoint())
	{
		return;
	}
	if (default.bRecalled)
	{
		R.ReturnLease("recalled");
	}
	else if (default.bPending && !default.bActed)
	{
		FirePending(R);
	}
	else
	{
		Why = ReturnReason(class'CoopRole'.static.LocalSlot());
		if (Why != "")
		{
			R.ReturnLease(Why);
		}
	}
}

// Why the holder (this machine, player Slot) gives the token back at this decision point, once its kept action had its
// chance (FirePending); "" while it keeps it: it acted, its player has nothing to do with it (a cancelled kept action, or
// one dropped while another player waits: bGiveBack), pressed End Turn or has no soldier that can act, or started no
// action within TokenIdleSeconds of the grant.
static function string ReturnReason(int Slot)
{
	if (default.bActed)
	{
		return "acted";
	}
	if (default.bGiveBack)
	{
		return default.GiveBackWhy;
	}
	if (default.bReady)
	{
		return "ready";
	}
	if (!HasActions(Slot))
	{
		return "no soldier of this player can act";
	}
	if (class'CoopDropWait'.static.Since(default.GrantedAt) >= default.TokenIdleSeconds)
	{
		return "idle";
	}
	return "";
}

// CoopTacticalRuleset, guest: the turn came here with the grant.
static function OnLeaseBegun()
{
	default.GrantedAt = Now();
	default.StreamedFrames = 0;
	`log("token held: acting in the shared turn at frame" @ (Frames() - 1) @ "(grant" @ default.LeaseEpoch $ ")",, 'CoopShared');
}

// TurnPhase_CoopLeaseReturn, guest: the frames and the kismet state are on the host. An action its player confirmed
// after acting asks for the token again.
static function SendRelease()
{
	local array<byte> Params;

	default.bLease = false;
	default.bRecalled = false;
	default.bGiveBack = false;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.LeaseEpoch, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.bFiredKept ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTokenRelease", Params);
	`log("token returned (" $ default.LeaseEnd $ "), grant" @ default.LeaseEpoch,, 'CoopShared');
	if (default.bPending)
	{
		RequestToken();
	}
}

// ------------------------------------------------------------------------------------------------------------------
// Every machine
// ------------------------------------------------------------------------------------------------------------------

// CoopTacticalRuleset's submission gate: an XCom soldier's player-input ability at the start of an event chain. True
// when this machine may submit it now. A holder acts once per grant: its next action waits, and asks for the token
// once the holder gave it back.
static function bool MayCommit(XComGameStateContext_Ability Context, XComGameState_Unit Unit, CoopTacticalRuleset R, bool bLatent)
{
	local int Controller, Me;

	Controller = ControllerOfUnit(Unit);
	Me = class'CoopRole'.static.LocalSlot();
	if (Controller != Me)
	{
		`log("commit refused:" @ Context.InputContext.AbilityTemplateName @ "of unit" @ Unit.ObjectID @ "is player" @ Controller
			$ "'s soldier, this is player" @ Me,, 'CoopShared');
		NotYourSoldier(Controller);
		return false;
	}
	if (LocalHolds(R) && !default.bActed)
	{
		default.bActed = true;
		default.bFiredKept = default.bFiring;     // the gate let a kept action through: its frames follow
		`log("commit allowed: player" @ Me @ "holds the token:" @ Context.InputContext.AbilityTemplateName @ "of unit" @ Unit.ObjectID,, 'CoopShared');
		return true;
	}
	if (FreeForHost(R))
	{
		GrantLocal();
		default.bActed = true;
		`log("commit allowed: player 0 took the free token:" @ Context.InputContext.AbilityTemplateName @ "of unit" @ Unit.ObjectID,, 'CoopShared');
		return true;
	}
	KeepPending(Context, R, bLatent);
	`log("commit held: player" @ Me @ "waits for the token (holder" @ default.Holder $ "):" @ Context.InputContext.AbilityTemplateName
		@ "of unit" @ Unit.ObjectID @ "on" @ Context.InputContext.PrimaryTarget.ObjectID,, 'CoopShared');
	if (!LocalHolds(R))
	{
		RequestToken();
	}
	return false;
}

// "Ann moves this soldier": the answer to this player's order to another player's soldier, shown at once
// (CoopToastPanel.ShowNow), with the game's sound for an order it refuses (UITacticalHUD_AbilityContainer).
static function NotYourSoldier(int Mover)
{
	local PlayerController PC;

	class'CoopToastPanel'.static.ShowNow(class'CoopRoster'.static.ShortName(Mover) @ "moves this soldier");
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (PC != none)
	{
		PC.PlaySound(SoundCue'SoundUI.NegativeSelection2Cue', true);
		`log("sound: NegativeSelection2Cue (player" @ Mover $ "'s soldier)",, 'CoopShared');
	}
}

// The confirmed action, to send once the token comes, as the player confirmed it: its path with the player's waypoints,
// its target, its area. It shows on the map at once, on every machine (CoopKeptOrder). An action confirmed while one is
// kept takes its place.
static function KeepPending(XComGameStateContext_Ability Context, CoopTacticalRuleset R, bool bLatent)
{
	if (default.bPending)
	{
		`log("kept action replaced: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource @ "by ability"
			@ Context.InputContext.AbilityRef.ObjectID @ "of unit" @ Context.InputContext.SourceObject.ObjectID,, 'CoopShared');
	}
	default.bPending = true;
	default.bGiveBack = false;
	default.PendingAbility = Context.InputContext.AbilityRef.ObjectID;
	default.PendingSource = Context.InputContext.SourceObject.ObjectID;
	default.PendingTarget = Context.InputContext.PrimaryTarget.ObjectID;
	default.PendingFrames = Frames();
	if (R != none)
	{
		R.PendingContext = Context;
		R.bPendingLatent = bLatent;
	}
	class'CoopKeptOrder'.static.Keep(Context);
}

// The kept action, now that this machine holds the token. It goes out unchanged only while the mission is as the
// player saw it (KeptStands) and, when kept actions of other players came first, only while they left it as the action
// needs it (KeptCheck). Otherwise it is dropped (DropPending).
static function FirePending(CoopTacticalRuleset R)
{
	local XComGameStateContext_Ability Context;
	local int Change;

	default.bPending = false;
	Context = R.PendingContext;
	R.PendingContext = none;
	if (Context == none || !KeptStands())
	{
		DropPending(false);
		return;
	}
	if (PendingMark() != default.PendingFrames)
	{
		`log("kept action follows queued actions: confirmed at frame" @ (default.PendingFrames - 1) $ ", their frames end at frame"
			@ (PendingMark() - 1),, 'CoopShared');
		Change = KeptCheck(Context);
		if (Change != KEPT_STANDS)
		{
			DropPending(Change == KEPT_TARGET);
			return;
		}
	}
	`log("kept action re-issued: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource @ "on" @ default.PendingTarget,, 'CoopShared');
	class'CoopKeptOrder'.static.End("it goes out");
	default.bFiring = true;
	if (R.bPendingLatent)
	{
		R.LatentSubmitGameStateContext(Context);
	}
	else
	{
		R.SubmitGameStateContext(Context);
	}
	default.bFiring = false;
}

// The kept action cannot go out as the player confirmed it (bTarget: its target changed, or the game's Validate refused
// it). The player, who holds the token, hears why (DropNotice) and confirms again; while another player waits for the
// token, it goes to that player first.
static function DropPending(bool bTarget)
{
	`log("kept action dropped: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource @ "(confirmed at frame"
		@ (default.PendingFrames - 1) $ ", the token came at frame" @ (default.FramesAtGrant - 1) $ ")",, 'CoopShared');
	LoseKept("kept action dropped", DropNotice(AvailabilityNow(), bTarget));
	default.GrantedAt = Now();
	if (default.Queue.Length > 0)
	{
		GiveBack("its kept action was dropped and player" @ default.Queue[0] @ "waits");
	}
}

// Whether the kept action's soldier may use its ability now, as the game's HUD asks it: a name of
// X2AbilityTemplateManager.AbilityAvailabilityCodes ('AA_Success' when it may); '' when the soldier or the ability is gone.
static function name AvailabilityNow()
{
	local XComGameState_Ability Ability;
	local XComGameState_Unit Unit;

	Ability = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(default.PendingAbility));
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(default.PendingSource));
	if (Ability == none || Unit == none)
	{
		return '';
	}
	return Ability.CanActivateAbility(Unit);
}

// The notice of a kept action the rules dropped, in the game's words where it has them: why its soldier cannot use the
// ability now (Code, as AvailabilityNow gives it: "Not enough action points."), that the ability is not available for its
// target (bTarget), else that the situation changed (m_strOrderChanged).
static function string DropNotice(name Code, bool bTarget)
{
	local string Words;

	if (Code != '' && Code != 'AA_Success' && Code != 'AA_UnknownError')
	{
		Words = class'X2AbilityTemplateManager'.static.GetDisplayStringForAvailabilityCode(Code);
		if (Words != "")
		{
			return Words;
		}
	}
	return bTarget ? class'UITacticalHUD_ShotHUD'.default.m_sMessageShotUnavailable : default.m_strOrderChanged;
}

// This machine's kept action ends without going out (Why, for the log): its marks go, the player hears the game's
// negative cue and reads Notice at once (CoopToastPanel.ShowNow), and the rules forget the action.
static function LoseKept(string Why, string Notice)
{
	local CoopTacticalRuleset R;

	default.bPending = false;
	R = Rules();
	if (R != none)
	{
		R.PendingContext = none;
	}
	class'CoopKeptOrder'.static.End(Why);
	class'CoopToastPanel'.static.ShowNow(Notice);
	NegativeCue(Why);
}

// The game's negative cue (the one of a refused HUD click, UITacticalHUD_AbilityContainer) on this machine.
static function NegativeCue(string Why)
{
	local PlayerController PC;

	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (PC != none)
	{
		PC.PlaySound(SoundCue'SoundUI.NegativeSelection2Cue', true, true);
	}
	`log("sound: NegativeSelection2Cue (" $ Why $ ")",, 'CoopShared');
}

// This machine's player has nothing to do with the token (Why): a token it holds goes back at its next decision point.
static function GiveBack(string Why)
{
	default.bGiveBack = true;
	default.GiveBackWhy = Why;
}

// This machine's player has a kept action it may cancel.
static function bool HasKept()
{
	return default.bPending && class'CoopTactical'.static.SharedTurns();
}

// This machine's player takes its kept action back (How: Escape, a right-click on its soldier; CoopTacticalInput), as it
// backs out of the game's targeting: the marks go with the game's sound of a closing menu, and no notice shows. Its
// request leaves the host's queue (WithdrawRequest), and a token that comes or is held goes back at once (GiveBack).
// False when nothing was kept.
static function bool CancelKept(string How)
{
	local CoopTacticalRuleset R;
	local XComPresentationLayerBase Pres;

	if (!default.bPending)
	{
		return false;
	}
	`log("kept action cancelled (" $ How $ "): ability" @ default.PendingAbility @ "of unit" @ default.PendingSource,, 'CoopShared');
	default.bPending = false;
	R = Rules();
	if (R != none)
	{
		R.PendingContext = none;
	}
	class'CoopKeptOrder'.static.End("cancelled");
	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres != none)
	{
		Pres.PlayUISound(eSUISound_MenuClose);
	}
	`log("sound: MenuClose (kept action cancelled)",, 'CoopShared');
	GiveBack("its player cancelled its kept action");
	if (default.bRequested)
	{
		WithdrawRequest();
	}
	return true;
}

// This machine's player asks for the token no more: the host takes it out of its queue ("CoopTokenWithdraw").
static function WithdrawRequest()
{
	default.bRequested = false;
	default.bSeenQueued = false;
	if (class'CoopRole'.static.IsHost())
	{
		TakeWithdrawal(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		return;
	}
	SendSlotCommand("CoopTokenWithdraw", class'CoopRole'.static.LocalSlot());
	`log("token request withdrawn by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
}

// Host: player Slot withdrew its request; it leaves the queue. A grant already on its way comes back from that player.
static function TakeWithdrawal(int Slot)
{
	default.Queue.RemoveItem(Slot);
	`log("shared turn: player" @ Slot @ "withdraws its request (queue:" @ SlotList(default.Queue) $ ")",, 'CoopShared');
	Broadcast();
}

// A kept action that follows the frames of other kept actions goes out only when those left it as the player built it
// (KEPT_STANDS): the ability's context holds the hit roll, the path and the targets of the confirm, and the game's own
// check (Validate) looks at the ability and the primary target only. Then the action may be submitted. Else
// KEPT_TARGET for a changed target, or a Validate refusal of an action with a primary target, and KEPT_CHANGED for the
// rest.
static function int KeptCheck(XComGameStateContext_Ability Context)
{
	local int Change;

	Change = KeptChange(Context);
	if (Change != KEPT_STANDS)
	{
		return Change;
	}
	if (!Context.Validate())
	{
		`log("kept action invalid after queued actions: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource,, 'CoopShared');
		return Context.InputContext.PrimaryTarget.ObjectID > 0 ? KEPT_TARGET : KEPT_CHANGED;
	}
	return KEPT_STANDS;
}

// A frame from the confirm up to the grant holds a state of the action's soldier (KEPT_CHANGED) or of a target (the
// primary one or those in its area; KEPT_TARGET), or a unit on a tile of the action's path (KEPT_CHANGED): another
// player's action changed what the player aimed at or where the soldier goes. A cover that another action destroyed is
// not a unit, and does not count. KEPT_STANDS when none does.
static function int KeptChange(XComGameStateContext_Ability Context)
{
	local XComGameState Frame;
	local XComGameState_Unit Unit;
	local array<int> Aimed;
	local StateObjectReference Ref;
	local PathingInputData Path;
	local TTile Tile;
	local int Index, Id;

	Aimed.AddItem(Context.InputContext.SourceObject.ObjectID);
	if (Context.InputContext.PrimaryTarget.ObjectID != 0)
	{
		Aimed.AddItem(Context.InputContext.PrimaryTarget.ObjectID);
	}
	foreach Context.InputContext.MultiTargets(Ref)
	{
		Aimed.AddItem(Ref.ObjectID);
	}
	for (Index = default.PendingFrames; Index < default.FramesAtGrant; Index++)
	{
		Frame = `XCOMHISTORY.GetGameStateFromHistory(Index);
		foreach Aimed(Id)
		{
			if (Frame.GetGameStateForObjectID(Id) != none)
			{
				`log("kept action changed by queued actions: object" @ Id @ "has a state in frame" @ Index,, 'CoopShared');
				return Id == Context.InputContext.SourceObject.ObjectID ? KEPT_CHANGED : KEPT_TARGET;
			}
		}
		foreach Frame.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			foreach Context.InputContext.MovementPaths(Path)
			{
				foreach Path.MovementTiles(Tile)
				{
					if (Unit.TileLocation.X == Tile.X && Unit.TileLocation.Y == Tile.Y && Unit.TileLocation.Z == Tile.Z)
					{
						`log("kept action changed by queued actions: unit" @ Unit.ObjectID @ "stands on its path in frame" @ Index,, 'CoopShared');
						return KEPT_CHANGED;
					}
				}
			}
		}
	}
	return KEPT_STANDS;
}

// The history length the mission had for the player's confirm: the length when it was made, moved past the frames of
// every kept action that fired right after it. A kept action was confirmed before this one, as the queue's order says,
// so the player knew it was coming; a frame that is not one of them, or an action the player chose after the others
// had begun, is a change the player did not see.
static function int PendingMark()
{
	local int Mark, i;

	Mark = default.PendingFrames;
	for (i = 0; i < default.KeptFrom.Length; i++)
	{
		if (default.KeptFrom[i] == Mark)
		{
			Mark = default.KeptTo[i];
		}
	}
	return Mark;
}

// No frame came between the confirm and the grant but those of kept actions that fired first.
static function bool KeptStands()
{
	return default.FramesAtGrant == PendingMark();
}

// Frames From up to To belong to a kept action of player Slot that fired. The host sends them to the guests.
static function AnnounceKept(int Slot, int From, int To)
{
	local array<byte> Params;

	if (To <= From)
	{
		return;
	}
	default.KeptFrom.AddItem(From);
	default.KeptTo.AddItem(To);
	`log("shared turn: kept action of player" @ Slot @ "went from frame" @ From @ "to frame" @ (To - 1),, 'CoopShared');
	if (class'CoopRole'.static.IsHost() && `XCOMNETMANAGER.HasConnections())
	{
		Params = KeptParams(Slot, From, To);
		`XCOMNETMANAGER.SendRemoteCommand("CoopTokenKept", Params);
	}
}

// "CoopTokenKept"(slot, from, to)
static function array<byte> KeptParams(int Slot, int From, int To)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(From, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(To, Params);
	return Params;
}

// Guest, "CoopTokenKept": the frames of a kept action that fired.
static function TakeKept(out array<byte> RawParams)
{
	local int From;

	class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	From = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.KeptFrom.AddItem(From);
	default.KeptTo.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams));
}

// Host: guest Slot returned the token, and the history now ends at To. When its action was a kept one, its frames count.
static function AnnounceReleased(int Slot, int To)
{
	if (Slot != NOBODY && default.bReleasedKept)
	{
		AnnounceKept(Slot, default.LeaseFrom, To);
	}
	default.bReleasedKept = false;
}

// This machine's player asks for the token.
static function RequestToken()
{
	if (default.bRequested)
	{
		return;
	}
	default.bRequested = true;
	default.bSeenQueued = false;
	default.bReady = false;
	default.bGiveBack = false;
	if (class'CoopRole'.static.IsHost())
	{
		if (!TakeRequest(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
		{
			Refused("the host refused it", default.m_strOrderLost);
		}
		Broadcast();
		return;
	}
	SendSlotCommand("CoopTokenRequest", class'CoopRole'.static.LocalSlot());
	`log("token requested by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
}

// This machine's request ends without a grant: nothing is asked or kept any more. A kept action ends with Notice
// (LoseKept).
static function Refused(string Why, string Notice)
{
	default.bRequested = false;
	default.bSeenQueued = false;
	`log("token request ended (" $ Why $ ")" $ (default.bPending ? ": the kept action is dropped" : ""),, 'CoopShared');
	if (default.bPending)
	{
		LoseKept(Why, Notice);
	}
}

// Host: the queue was emptied as an initiative began; the host's own request, if any, went with it.
static function EndLocalRequest(string Why)
{
	if (default.bRequested || default.bPending)
	{
		Refused(Why, default.m_strOrderLost);
	}
}

// The End Turn button (CoopTacticalController.PerformEndTurn) in a shared turn: the player is ready, and asks for
// nothing. A holder gives the token back at its next decision point (HolderTick, HostStep).
static function PressReady()
{
	if (default.bRequested || default.bPending)
	{
		Refused("this player is ready", default.m_strOrderEndTurn);
	}
	default.bReady = true;
	if (class'CoopRole'.static.IsHost())
	{
		MarkReady(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		Broadcast();
		return;
	}
	SendSlotCommand("CoopReady", class'CoopRole'.static.LocalSlot());
	`log("ready sent by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
}

// A frame that leaves an open picker open: a move of an XCom soldier (the ability StandardMove, interrupted or not), the
// game's change frames that count it (Analytics Unit Moved) and that give an enemy that sees it its knowledge of the
// soldier (UpdateAlertData), and a kismet frame whose sequence op shows nothing (KismetShowsNothing). Why: what it is
// when it is not. Any other context is one a player must see with the targeting closed: a shot, an alien's reveal or
// first sighting, a break of the squad's concealment, a mission rule that shows something, a world effect on the
// soldier. The team reads from the frame's own state of the soldier, the frame the history shows may be older.
// A move is interrupted at a tile when anything submits a frame there (X2GameRuleset.SubmitGameStateContext_Internal
// keeps the interrupted frame only then): an overwatch shot, the first sighting of a group, and also the change frame
// of an alerted enemy that sees the soldier at that tile (XComGameState_Unit.OnUnitEnteredTile, UpdateAlertData), which
// shows nothing. Once the squad's concealment is broken nearly every move in an enemy's sight is interrupted so, and in
// run 20261209-003920-test_shared_picker-2o6y3xjz such a move ("frame 512: an interrupted move") closed a partner's
// picker. What interrupted a move has frames of its own between the interrupted and the resumed one, judged here each.
static function bool FramePlain(int Index, out string Why)
{
	local XComGameStateHistory History;
	local XComGameStateContext Context;
	local XComGameStateContext_Ability Ability;
	local XComGameStateContext_ChangeContainer Change;
	local XComGameStateContext_Kismet Kismet;
	local XComGameState_Unit Unit;

	History = `XCOMHISTORY;
	Context = History.GetGameStateFromHistory(Index, eReturnType_Reference).GetContext();
	Ability = XComGameStateContext_Ability(Context);
	Change = XComGameStateContext_ChangeContainer(Context);
	Kismet = XComGameStateContext_Kismet(Context);
	if (Change != none && (Change.ChangeInfo == "Analytics Unit Moved" || Left(Change.ChangeInfo, 17) == "UpdateAlertData ["))
	{
		return true;    // the game's count of a move, an enemy's knowledge of a unit: no visualization of their own
	}
	if (Kismet != none)
	{
		return KismetShowsNothing(Kismet, Why);
	}
	if (Ability == none)
	{
		Why = string(Context.Class.Name) @ Context.SummaryString();
		return false;
	}
	if (Ability.InputContext.AbilityTemplateName != 'StandardMove')
	{
		Why = "ability" @ Ability.InputContext.AbilityTemplateName;
		return false;
	}
	Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ability.InputContext.SourceObject.ObjectID, eReturnType_Reference, Index));
	if (Unit == none || Unit.GetTeam() != eTeam_XCom)
	{
		Why = "a move of a unit that is not on the XCom team";
		return false;
	}
	return true;
}

// A kismet frame whose sequence op builds no visualization: the replay shows nothing for it. The map's kismet answers a
// soldier's sight of a unit or an object it had not seen with frames of its own (SeqEvent_UnitSawObject, then
// SeqCond_CompareUnit), and Bob's 2-tile move closed Ann's picker with one (run
// 20261208-181340-test_shared_picker-pp7tc5s0, frame 443). XComGameStateContext_Kismet builds a visualization only for its
// own op, and only when that op is an X2KismetSeqOpVisualizer (a narrative, a matinee, a camera fade, a unit's change),
// so an op that shows something closes the picker with a frame of its own. The frame names its op by name ("Kismet:
// SeqEvent_UnitSawObject_1"); an op this machine cannot find counts as one that shows something.
static function bool KismetShowsNothing(XComGameStateContext_Kismet Context, out string Why)
{
	local array<SequenceObject> Ops;
	local string Summary, Reason;

	Summary = Context.SummaryString();
	Ops = KismetOps(KismetOpName(Summary));
	if (OpsShowNothing(Ops, Reason))
	{
		return true;
	}
	Why = string(Context.Class.Name) @ Summary $ ":" @ Reason;
	return false;
}

// The name of the op a kismet frame's summary names ("Kismet: SeqEvent_UnitSawObject_1"); empty when this machine does
// not hold the op ("Kismet: SeqOp not found: ...").
static function string KismetOpName(string Summary)
{
	if (Left(Summary, 8) != "Kismet: " || Left(Summary, 23) == "Kismet: SeqOp not found")
	{
		return "";
	}
	return Mid(Summary, 8);
}

// The sequence ops of this map's kismet with that name. Ops of the same name in two levels are all returned: the frame
// names an op by its name and its map only (CoopAction_PlayMatinee).
static function array<SequenceObject> KismetOps(string OpName)
{
	local array<SequenceObject> All, Named;
	local SequenceObject Op;
	local WorldInfo World;
	local Sequence Root;

	World = class'WorldInfo'.static.GetWorldInfo();
	Root = (World != none) ? World.GetGameSequence() : none;
	if (Root != none && OpName != "")
	{
		Root.FindSeqObjectsByClass(class'SequenceOp', true, All);
		foreach All(Op)
		{
			if (string(Op.Name) == OpName)
			{
				Named.AddItem(Op);
			}
		}
	}
	return Named;
}

// The ops a kismet frame names show nothing: there is one at least, and none builds a visualization. Why: else, why not.
static function bool OpsShowNothing(array<SequenceObject> Ops, out string Why)
{
	local SequenceObject Op;

	if (Ops.Length == 0)
	{
		Why = "no op of that name on this machine";
		return false;
	}
	foreach Ops(Op)
	{
		if (X2KismetSeqOpVisualizer(Op) != none)
		{
			Why = "its op" @ Op.Class.Name @ "shows something";
			return false;
		}
	}
	return true;
}

// Every frame from From to To (history indices) is plain (FramePlain); else Why names the first that is not, with its
// index.
static function bool FramesPlain(int From, int To, out string Why)
{
	local string Reason;
	local int i;

	for (i = From; i <= To; i++)
	{
		if (!FramePlain(i, Reason))
		{
			Why = "frame" @ i $ ":" @ Reason;
			return false;
		}
	}
	return true;
}

// The frames from From to To, one "index: context summary" each, an ability's interruption status with it: the log
// names what a picker stayed or closed for. At most FRAME_TEXT_MAX frames, then how many more.
static function string FramesText(int From, int To)
{
	local XComGameStateContext Context;
	local XComGameStateContext_Ability Ability;
	local string Text;
	local int i;

	for (i = From; i <= To && i < From + FRAME_TEXT_MAX; i++)
	{
		Context = `XCOMHISTORY.GetGameStateFromHistory(i, eReturnType_Reference).GetContext();
		Ability = XComGameStateContext_Ability(Context);
		Text $= (Text == "" ? "" : "; ") $ i $ ":" @ Context.Class.Name @ Context.SummaryString()
			$ ((Ability != none && Ability.InterruptionStatus == eInterruptionStatus_Interrupt) ? " (interrupted)"
			: ((Ability != none && Ability.InterruptionStatus == eInterruptionStatus_Resume) ? " (resumed)" : ""));
	}
	return Text $ ((To >= From + FRAME_TEXT_MAX) ? "; and" @ string(To - From + 1 - FRAME_TEXT_MAX) @ "more" : "");
}

// A machine that watches (CoopTacticalRuleset in PerformingReplay) just received frames: a partial history, or a
// whole one the host relays. The sender sends whole event chains only (HostStreamDue, GuestStreamDue, AlienStreamDue),
// so the frames the replay has yet to show are all there is to know of what it shows next, and the context of each is
// in the history now, before the replay steps the first of them. An open picker of this machine's player then stays
// open through frames that are all a plain move, and closes at once, before the replay shows them, on any other. A
// picker left open under a shot's or a reveal's visualization holds its camera on top of the stack: the look-at cameras
// of those visualizations never arrive (CONTRIBUTING "Shared turns" 5).
static function FramesArrived(CoopTacticalRuleset R, string Via)
{
	local CoopTacticalController PC;
	local string Why;
	local int From, To;

	default.PickerFrames = 0;
	if (R == none || !class'CoopTactical'.static.SharedTurns() || !default.bTurnActive || !R.IsInState('PerformingReplay'))
	{
		return;
	}
	PC = CoopTacticalController(R.GetALocalPlayerController());
	if (PC == none || !PC.PickerOpen())
	{
		return;
	}
	From = R.ShownFrame() + 1;
	To = Frames() - 1;
	if (From <= To && !FramesPlain(From, To, Why))
	{
		PC.LookOnly(false, "the frames that arrived by" @ Via @ "are not a plain move (" $ Why $ ")");
		`log("picker frames" @ From @ "to" @ To $ ":" @ FramesText(From, To),, 'CoopShared');
		return;
	}
	default.PickerFrames = Frames();
	if (From <= To)
	{
		`log("picker kept: frames" @ From @ "to" @ To @ "(by" @ Via $ ") are plain moves; the open targeting of soldier"
			@ PC.ControllingUnit.ObjectID @ "stays open while they show",, 'CoopShared');
		`log("picker frames" @ From @ "to" @ To $ ":" @ FramesText(From, To),, 'CoopShared');
	}
}

// This watching machine's open picker stays open now: every frame of the history was judged plain when it arrived
// (FramesArrived), and the picker is still open.
static function bool PickerStays(CoopTacticalRuleset R)
{
	local CoopTacticalController PC;

	PC = CoopTacticalController(R.GetALocalPlayerController());
	return R.IsInState('PerformingReplay') && default.PickerFrames >= Frames() && PC != none && PC.PickerOpen();
}

// The replay's start (CoopReplayMgr.SetInputState) leaves the input as it is once, when the grant to a guest kept the
// open picker.
static function bool TakePickerHold()
{
	local bool bHeld;

	bHeld = default.bPickerHold;
	default.bPickerHold = false;
	return bHeld;
}

// CoopTacticalRuleset.SharedTick on a machine that watches: the "CoopShown" answer (guest) or, every PROGRESS_SECONDS
// until then, "CoopShowProgress", and the look-only input.
static function WatcherTick(CoopTacticalRuleset R)
{
	local bool bCaughtUp;

	bCaughtUp = R.IsInState('PerformingReplay') && R.CoopReplay().CurrentHistoryFrame >= Frames() - 1
		&& !class'XComGameStateVisualizationMgr'.static.VisualizerBusy();
	if (class'CoopRole'.static.IsGuest() && default.AskedShow > default.AnsweredShow && bCaughtUp)
	{
		default.AnsweredShow = default.AskedShow;
		SendShown(default.AnsweredShow);
	}
	else if (class'CoopRole'.static.IsGuest() && default.AskedShow > default.AnsweredShow && R.IsInState('PerformingReplay')
		&& class'CoopDropWait'.static.Since(default.ProgressSentAt) >= PROGRESS_SECONDS)
	{
		default.ProgressSentAt = Now();
		SendProgress(default.AskedShow, R.CoopReplay().CurrentHistoryFrame);
	}
	if (bCaughtUp && default.bTurnActive && !default.bLookOnly)
	{
		CoopTacticalController(R.GetALocalPlayerController()).LookOnly(true);
		default.bLookOnly = true;
		`log("look-only input on at frame" @ (Frames() - 1) $ ": this machine shows the newest frame; input"
			@ CoopTacticalController(R.GetALocalPlayerController()).GetInputState(),, 'CoopShared');
	}
	else if ((!bCaughtUp || !default.bTurnActive) && default.bLookOnly && !(default.bTurnActive && PickerStays(R)))
	{
		default.bLookOnly = false;
		if (R.IsInState('PerformingReplay'))
		{
			CoopTacticalController(R.GetALocalPlayerController()).LookOnly(false);
			`log("look-only input off at frame" @ (Frames() - 1) $ ":" @ (default.bTurnActive ? "new frames to show" : "the shared turn ended")
				$ "; input" @ CoopTacticalController(R.GetALocalPlayerController()).GetInputState(),, 'CoopShared');
		}
		else
		{
			// the turn's decision gives the input for the selected soldier (CoopTacticalController.GiveInputBack)
			`log("look-only input off at frame" @ (Frames() - 1) $ ": this machine plays the turn; input left"
				@ CoopTacticalController(R.GetALocalPlayerController()).GetInputState(),, 'CoopShared');
		}
	}
}

// "CoopShowProgress"(slot, query, frame, hung): the frame this guest's replay shows, and whether a visualization action
// it runs is past its time-out.
static function SendProgress(int Query, int Frame)
{
	local array<byte> Params;
	local X2Action Action;
	local bool bHung;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'X2Action', Action)
	{
		bHung = bHung || (Action.IsInState('Executing') && Action.IsTimedOut());
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Query, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Frame, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bHung ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopShowProgress", Params);
	`log("show progress: frame" @ Frame @ "of" @ (Frames() - 1) @ "hung=" $ class'CoopHarness'.static.BoolStr(bHung) @ "(query" @ Query $ ")",, 'CoopShared');
}

static function SendShown(int ShowEpochValue)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ShowEpochValue, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopShown", Params);
	`log("shown frames up to" @ (Frames() - 1) @ "(query" @ ShowEpochValue $ ")",, 'CoopShared');
}

// The words under "SHARED TURN" on the turn counter of player Me in a running shared turn (CoopTurnCounter): who acts, or
// that the holder lost contact (LostContact); whether this player's kept order goes next or waits, also while nobody
// holds the token; with nobody acting and the host waiting for nothing, that players are not ready (the dial counts
// them). "" while the turn's first frames or the last action go to the players (PHASE_START, PHASE_SYNC) or the players
// watch it (PHASE_SHOWN): these pass in about a second, so the counter keeps its last line and shows WaitLine only
// once they last. The words are the m_str strings of this class.
static function string CounterLine(int Me)
{
	local string HolderName;
	local int Place;

	if (default.Holder == Me)
	{
		return default.m_strYouAct;
	}
	Place = default.Queue.Find(Me);
	if (default.Holder == NOBODY)
	{
		if (Place != INDEX_NONE || default.bPending)
		{
			return Place > 0 ? default.m_strOrderWaits : default.m_strNext;
		}
		return default.Phase == PHASE_FREE ? default.m_strNotReady : "";
	}
	HolderName = class'CoopRoster'.static.ShortName(default.Holder);
	if (LostContact(default.Holder))
	{
		return Repl(default.m_strLostContact, "%NAME", HolderName);
	}
	if (Place == INDEX_NONE && !default.bPending)
	{
		return Repl(default.m_strActs, "%NAME", HolderName);
	}
	return Place > 0 ? default.m_strOrderWaits : Repl(default.m_strActsNext, "%NAME", HolderName);
}

// The line under "SHARED TURN" once a state that CounterLine leaves out lasts (CoopTurnCounter.WAIT_SHOW_SECONDS): whom
// the turn waits for. The host waits for the guests whose acknowledgement of its last send (PHASE_START, PHASE_SYNC) or
// whose "CoopShown" (PHASE_SHOWN) is missing; a guest that shows the newest frame (look-only input) waits for the
// others. "" while the wait is this machine's own: a guest that still shows the action, a host that waits for no guest.
static function string WaitLine()
{
	local array<string> Names;
	local array<int> Slots;
	local int Slot;

	if (class'CoopRole'.static.IsHost())
	{
		Slots = default.Phase == PHASE_SHOWN ? default.ShownMissing : default.SyncAckSlots;
		foreach Slots(Slot)
		{
			Names.AddItem(class'CoopTurnCounter'.static.Clean(class'CoopRoster'.static.ShortName(Slot)));
		}
		if (Slots.Length == 1 && LostContact(Slots[0]))
		{
			return Repl(default.m_strLostContact, "%NAME", Names[0]);
		}
	}
	else if (default.bLookOnly)
	{
		Names = class'CoopTurnCounter'.static.Others();
	}
	if (Names.Length == 0)
	{
		return "";
	}
	return Names.Length == 1 ? Repl(default.m_strWaitFor, "%NAME", Names[0]) : default.m_strWaitPlayers;
}

// The game of player Slot left the session: on the host its connection closed, also while the roll call that followed
// runs (CoopRole.LiveGuest); on a guest the host's roster says it reconnects or left.
static function bool LostContact(int Slot)
{
	local int PState;

	if (class'CoopRole'.static.IsHost())
	{
		return Slot > 0 && !class'CoopRole'.static.LiveGuest(Slot);
	}
	PState = class'CoopRoster'.static.StateOf(Slot);
	return PState == class'CoopRoster'.const.PS_RECONNECTING || PState == class'CoopRoster'.const.PS_LEFT;
}

// One line with the token's state on this machine, for the test logs (@sharedstate).
static function string Describe()
{
	return "shared state: active=" $ class'CoopHarness'.static.BoolStr(default.bTurnActive) @ "holder=" $ default.Holder
		@ "phase=" $ default.Phase @ "queue=" $ SlotList(default.Queue) @ "ready=" $ SlotList(default.ReadySlots)
		@ "lease=" $ class'CoopHarness'.static.BoolStr(default.bLease) @ "requested=" $ class'CoopHarness'.static.BoolStr(default.bRequested)
		@ "pending=" $ class'CoopHarness'.static.BoolStr(default.bPending) @ "lookonly=" $ class'CoopHarness'.static.BoolStr(default.bLookOnly)
		@ "giveback=" $ class'CoopHarness'.static.BoolStr(default.bGiveBack) @ "frames=" $ Frames();
}

// Host: a command of the shared turn from guest Slot (RawParams: what follows the slot). A slot whose connection is
// not live is ignored (CoopRole.LiveGuest). R is the tactical ruleset; none only in a script test.
static function HostCommand(string Command, int Slot, array<byte> RawParams, CoopTacticalRuleset R)
{
	local int Value, Index;

	if (!class'CoopRole'.static.LiveGuest(Slot))
	{
		`log("shared turn:" @ Command @ "of player" @ Slot @ "ignored: its connection is not live",, 'CoopShared');
		return;
	}
	if (Command == "CoopTokenRequest")
	{
		if (!TakeRequest(Slot))
		{
			SendSlotCommand("CoopTokenRefused", Slot);
		}
		Broadcast();
	}
	else if (Command == "CoopTokenWithdraw")
	{
		TakeWithdrawal(Slot);
	}
	else if (Command == "CoopTokenRelease")
	{
		Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (default.Holder != Slot || Value != default.Epoch || R == none || !R.IsInState('PerformingReplay'))
		{
			`log("shared turn: release by player" @ Slot @ "of grant" @ Value @ "ignored (holder" @ default.Holder
				@ "grant" @ default.Epoch $ ")",, 'CoopShared');
			return;
		}
		`log("shared turn: player" @ Slot @ "returns the token (grant" @ Value $ ")",, 'CoopShared');
		default.bReleasedKept = Index != 0;
		default.ReleasedSlot = Slot;
		class'CoopTacticalNet'.static.ReleaseRelay();
	}
	else if (Command == "CoopShown")
	{
		Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (Value == default.ShowEpoch)
		{
			default.ShownMissing.RemoveItem(Slot);
		}
	}
	else if (Command == "CoopShowProgress")
	{
		Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		TakeProgress(Slot, Value, Index, class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) != 0);
	}
	else if (Command == "CoopReady")
	{
		MarkReady(Slot);
		Broadcast();
	}
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local CoopTacticalRuleset R;
	local int Slot, Value, InitiativeID, Index;

	if (Left(Command, 9) != "CoopToken" && Command != "CoopShowQuery" && Command != "CoopShown" && Command != "CoopShowProgress"
		&& Command != "CoopReady")
	{
		return;
	}
	R = Rules();
	if (R == none || !class'CoopTactical'.static.SharedTurns())
	{
		return;
	}
	if (class'CoopRole'.static.IsHost())
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		HostCommand(Command, Slot, RawParams, R);
		return;
	}
	if (Command == "CoopTokenState")
	{
		TakeState(RawParams);
		return;
	}
	if (Command == "CoopTokenKept")
	{
		TakeKept(RawParams);
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (Command == "CoopShowQuery")
	{
		default.AskedShow = Slot;
	}
	else if (Command == "CoopTokenRefused" && Slot == class'CoopRole'.static.LocalSlot())
	{
		Refused("the host refused it", default.m_strOrderLost);
	}
	else if (Command == "CoopTokenRecall" && Slot == class'CoopRole'.static.LocalSlot())
	{
		Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (default.bLease && Value == default.LeaseEpoch && !default.bRecalled)
		{
			default.bRecalled = true;
			`log("token recalled by the host (grant" @ Value $ "): the rules wait in" @ ((Rules() != none) ? Rules().WhereWaiting() : "none"),, 'CoopShared');
		}
	}
	else if (Command == "CoopTokenGrant")
	{
		InitiativeID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		default.Holder = Slot;
		if (Slot != class'CoopRole'.static.LocalSlot())
		{
			return;
		}
		default.bRequested = false;
		default.bSeenQueued = false;
		default.bLease = true;
		default.LeaseEpoch = Value;
		default.LeaseEnd = "";
		default.FramesAtGrant = Frames();    // the frames this machine's take-over adds go back with its action
		default.bActed = false;
		default.bFiredKept = false;
		default.bRecalled = false;
		`log("token granted (grant" @ Value $ "): taking the turn at initiative" @ InitiativeID @ "index" @ Index,, 'CoopShared');
		R.TakeLease(InitiativeID, Index);
	}
}

// Guest, "CoopTokenState"(active, holder, phase, queue..., ready..., waited-for count). A request that the host's queue named once and
// no longer names, while this guest does not hold the token, is over: the guest pressed End Turn, or the host emptied
// the queue as a new initiative began. A state the host sent before the request reached it does not name it yet.
static function TakeState(out array<byte> RawParams)
{
	local int Count, i, Me;

	default.bTurnActive = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) != 0;
	default.Holder = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.Phase = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	default.Queue.Length = 0;
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	for (i = 0; i < Count; i++)
	{
		default.Queue.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams));
	}
	default.ReadySlots.Length = 0;
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	for (i = 0; i < Count; i++)
	{
		default.ReadySlots.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams));
	}
	default.Remaining = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Me = class'CoopRole'.static.LocalSlot();
	if (!default.bTurnActive && (default.bRequested || default.bPending))
	{
		Refused("the shared turn ended", default.m_strOrderLost);
	}
	else if (default.Queue.Find(Me) != INDEX_NONE)
	{
		default.bSeenQueued = default.bRequested;
	}
	else if (default.bRequested && default.bSeenQueued && default.Holder != Me)
	{
		Refused("the host's queue no longer holds it", default.m_strOrderLost);
	}
	if (!default.bTurnActive)
	{
		default.bReady = false;
		default.bGiveBack = false;
		default.KeptFrom.Length = 0;
		default.KeptTo.Length = 0;
		class'CoopKeptOrder'.static.ForgetAll("the shared turn ended");
	}
}

defaultproperties
{
	TokenIdleSeconds=15
	ShownWaitSeconds=30
}
