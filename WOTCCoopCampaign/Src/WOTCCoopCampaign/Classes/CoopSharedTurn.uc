//---------------------------------------------------------------------------------------
//  FILE:    CoopSharedTurn.uc
//  PURPOSE: Shared turns (CoopTactical.TurnMode=Shared; CONTRIBUTING "Shared turns"): the players act in one XCOM turn,
//           one action at a time, under a token the host keeps.
//           Host: the queue of requests ("CoopTokenRequest"), the holder, the ready marks ("CoopReady"), the sync after
//           each action (its own partial history, or the relay of a guest's) and the wait until every watching guest has
//           shown it ("CoopShowQuery" / "CoopShown"). It grants the token to the first player in the queue: to itself
//           with a call, to a guest with a hand-over (CoopTacticalRuleset.TurnPhase_CoopLeaseOut, "CoopTokenGrant").
//           Each change goes to the guests as "CoopTokenState" for their status line and their look-only input.
//           Holder: acts once, then returns the token (a guest: CoopTacticalRuleset.TurnPhase_CoopLeaseReturn,
//           "CoopTokenRelease").
//           Every machine: an ability its player confirms without the token is refused by the ruleset's submission
//           gate (MayCommit), kept here, and re-issued once the token comes (FirePending).
//           A plain Object: its state lives in class defaults (config only so the defaults may be written).
//---------------------------------------------------------------------------------------
class CoopSharedTurn extends Object config(CoopCampaign);

const PHASE_FREE = 0;     // nobody acts, and every watching guest has shown the last action
const PHASE_HELD = 1;     // a player holds the token
const PHASE_SYNC = 2;     // host: its frames went to the guests, acks missing
const PHASE_SHOWN = 3;    // host: "CoopShown" answers missing
const PHASE_START = 4;    // host: the shared turn began; its first frames have yet to reach the guests
const NOBODY = -1;

var config int TokenIdleSeconds;    // a holder who starts no action in this time returns the token
var config int ShownWaitSeconds;    // the longest the host waits for a guest to show an action

var config bool bInited;
// host
var config bool bTurnActive;        // a shared XCom initiative runs (guests: as the last "CoopTokenState" said)
var config int Holder;              // the slot that holds the token (NOBODY: free)
var config int Phase;
var config int Epoch;               // counts grants; a release names its grant's
var config array<int> Queue;        // slots waiting for the token, in the order their requests came
var config array<int> ReadySlots;   // slots whose player pressed End Turn in this turn
var config array<int> ShownMissing; // guests whose "CoopShown" for ShowEpoch is missing
var config int ShowEpoch;
var config int ShownSince;
var config int SentFrames;          // the history length of the host's last send to the guests
var config int SyncedFrames;        // the history length every guest acknowledged last
var config bool bShownNeeded;       // an action reached the guests since the last shown wait
var config int ReleasedSlot;        // a guest returned the token; the host takes the turn back after the relay (NOBODY: none)
var config bool bEnding;            // the host asked the game to end the XCOM turn
var config bool bDirty;             // the token's state changed in this host tick: the guests hear of it at its end
// this machine as the holder
var config int GrantedAt;           // clock seconds of the grant
var config int FramesAtGrant;       // history length as the grant came, before this machine took the turn
var config bool bActed;             // the gate let this machine's player act since the grant
var config bool bLease;             // guest: this machine holds the token
var config int LeaseEpoch;          // guest: the grant it holds
var config string LeaseEnd;         // guest: why it returns the token
// this machine
var config bool bRequested;         // a request is on its way or queued
var config bool bSeenQueued;        // guest: a "CoopTokenState" named this guest in the queue since its request
var config int AskedShow;           // guest: the last "CoopShowQuery"
var config int AnsweredShow;
var config bool bLookOnly;          // watcher: the active-unit input is on for looking
var config string KnownQueue, KnownReady;   // guest: as the last "CoopTokenState" said (slot lists)
// the ability this machine's player confirmed without the token
var config bool bPending;
var config int PendingAbility, PendingSource, PendingTarget;
var config array<vector> PendingLocations;
var config bool bPendingMove;
var config int PendingX, PendingY, PendingZ;    // a move's destination tile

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
}

// Nothing held, asked, kept or awaited: a new map, or a test.
static function Reset()
{
	default.bTurnActive = false;
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	default.Queue.Length = 0;
	default.ReadySlots.Length = 0;
	default.ShownMissing.Length = 0;
	default.SentFrames = 0;
	default.SyncedFrames = 0;
	default.bActed = false;
	default.bShownNeeded = false;
	default.ReleasedSlot = NOBODY;
	default.bEnding = false;
	default.bLease = false;
	default.bRequested = false;
	default.bSeenQueued = false;
	default.AskedShow = 0;
	default.AnsweredShow = 0;
	default.bLookOnly = false;
	default.KnownQueue = "";
	default.KnownReady = "";
	default.bPending = false;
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
		default.bTurnActive = true;
		default.Holder = NOBODY;
		default.Phase = PHASE_START;
		default.Queue.Length = 0;
		EndLocalRequest("the turn began again");
		default.ReadySlots.Length = 0;
		default.ShownMissing.Length = 0;
		default.ReleasedSlot = NOBODY;
		default.bEnding = false;
		`log("shared turn begins: initiative" @ Group.ObjectID @ "with" @ Group.m_arrMembers.Length @ "units",, 'CoopShared');
		Broadcast();
	}
	else if (default.bTurnActive)
	{
		default.bTurnActive = false;
		default.Holder = NOBODY;
		default.Queue.Length = 0;
		EndLocalRequest("the shared turn ended");
		`log("shared turn ends",, 'CoopShared');
		Broadcast();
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
	HostStep(R);
	if (default.bDirty)
	{
		default.bDirty = false;
		Broadcast();
	}
}

static function HostStep(CoopTacticalRuleset R)
{
	local int Next;

	if (!default.bTurnActive || !R.AtDecisionPoint())
	{
		return;    // an action, what it set off and their visualization still run
	}
	if (default.Holder == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		if (default.bPending && !default.bActed)
		{
			FirePending(R);
			return;
		}
		else if (default.bActed)
		{
			ReleaseLocal("acted");
		}
		else if (!HasActions(default.Holder))
		{
			ReleaseLocal("no soldier of this player can act");
		}
		else if (class'CoopDropWait'.static.Since(default.GrantedAt) >= default.TokenIdleSeconds)
		{
			ReleaseLocal("idle");
		}
		else
		{
			return;
		}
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
		if (R.AcksNeeded > 0)
		{
			return;
		}
		default.SyncedFrames = default.SentFrames;
		StartShown();
		return;
	}
	if (default.Phase == PHASE_FREE && default.bShownNeeded)
	{
		StartShown();
		return;
	}
	if (default.Phase == PHASE_SHOWN)
	{
		if (default.ShownMissing.Length > 0 && class'CoopDropWait'.static.Since(default.ShownSince) < default.ShownWaitSeconds)
		{
			return;
		}
		if (default.ShownMissing.Length > 0)
		{
			`log("shared turn: stopped waiting after" @ default.ShownWaitSeconds @ "s for players" @ SlotList(default.ShownMissing)
				@ "to show frames up to" @ (default.SyncedFrames - 1),, 'CoopShared');
		}
		else
		{
			`log("shared turn: every watching guest has shown frames up to" @ (default.SyncedFrames - 1),, 'CoopShared');
		}
		default.ShownMissing.Length = 0;
		default.Phase = PHASE_FREE;
		default.bDirty = true;
	}
	if (Frames() > default.SyncedFrames && class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		return;    // frames since the last send: the guests get them before anyone takes the token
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
		`log("shared turn: token granted to player" @ Next @ "(grant" @ default.Epoch $ ")",, 'CoopShared');
		R.LeaseOut(Next, default.Epoch);
	}
	else if (!default.bEnding && AllReady())
	{
		default.bEnding = true;
		`log("shared turn: every player is ready: the host ends the XCOM turn",, 'CoopShared');
		CoopTacticalController(R.GetALocalPlayerController()).EndSharedTurn();
	}
}

// The host sends frames only while every connected guest holds the mission and no whole history goes out.
static function bool MaySync()
{
	local int Slot;

	if (class'CoopTacticalNet'.default.MissionAckSlots.Length > 0 || class'CoopTacticalNet'.default.HeldSend != ""
		|| class'CoopTacticalNet'.default.RelayAckSlots.Length > 0 || class'CoopTacticalNet'.default.bRelayPending)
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
	R.AcksNeeded = class'CoopRole'.default.ConnectedSlots.Length;
	`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	class'CoopHistoryPacer'.static.TakeOver();
	`log("shared turn: frames up to" @ (default.SentFrames - 1) @ "sent to" @ R.AcksNeeded @ "guests",, 'CoopShared');
}

static function StartShown()
{
	local int Slot;

	default.bShownNeeded = false;
	default.ShowEpoch++;
	default.ShownMissing.Length = 0;
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (class'CoopDropWait'.static.IsReady(Slot))
		{
			default.ShownMissing.AddItem(Slot);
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

// CoopTacticalRuleset.SharedTick, host, while it watches a guest that holds the token: the guest's release takes the turn
// back once the guests have the relayed frames.
static function HostWatchTick(CoopTacticalRuleset R)
{
	if (default.ReleasedSlot == NOBODY || class'CoopTacticalNet'.default.RelayAckSlots.Length > 0
		|| class'CoopTacticalNet'.default.bRelayPending)
	{
		return;
	}
	`log("shared turn: player" @ default.ReleasedSlot @ "returned the token; the host runs the turn again",, 'CoopShared');
	TakeBack(R, "player" @ default.ReleasedSlot @ "returned the token");
}

static function TakeBack(CoopTacticalRuleset R, string Why)
{
	default.Holder = NOBODY;
	default.Phase = PHASE_FREE;
	default.ReleasedSlot = NOBODY;
	default.SyncedFrames = Frames();
	default.bShownNeeded = true;
	Broadcast();
	R.TakeLeaseBack(Why);
}

// Every player of the shared turn is ready: they pressed End Turn, or none of the soldiers they move can act. A guest
// whose drop or launch wait runs is not.
static function bool AllReady()
{
	local array<int> Slots;
	local int Slot;

	for (Slot = 1; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopDropWait'.static.IsAwaited(Slot))
		{
			return false;
		}
	}
	Slots = Players();
	foreach Slots(Slot)
	{
		if (default.ReadySlots.Find(Slot) == INDEX_NONE && HasActions(Slot))
		{
			return false;
		}
	}
	return true;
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
	if (default.Phase == PHASE_SYNC && R.IsInState('TurnPhase_UnitActions'))
	{
		R.AcksNeeded = Max(0, R.AcksNeeded - 1);
	}
	`log("shared turn: player" @ Slot @ "left" $ (bHeld ? " holding the token" : ""),, 'CoopShared');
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

// "CoopTokenState"(active, holder, phase, queue..., ready...) to every guest.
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

// CoopTacticalRuleset.SharedTick, guest, while it holds the token (TurnPhase_UnitActions).
static function HolderTick(CoopTacticalRuleset R)
{
	if (!default.bLease || !R.AtDecisionPoint())
	{
		return;
	}
	if (default.bPending && !default.bActed)
	{
		FirePending(R);
	}
	else if (default.bActed)
	{
		R.ReturnLease("acted");
	}
	else if (!HasActions(class'CoopRole'.static.LocalSlot()))
	{
		R.ReturnLease("no soldier of this player can act");
	}
	else if (class'CoopDropWait'.static.Since(default.GrantedAt) >= default.TokenIdleSeconds)
	{
		R.ReturnLease("idle");
	}
}

// CoopTacticalRuleset, guest: the turn came here with the grant.
static function OnLeaseBegun()
{
	default.GrantedAt = Now();
	`log("token held: acting in the shared turn at frame" @ (Frames() - 1) @ "(grant" @ default.LeaseEpoch $ ")",, 'CoopShared');
}

// TurnPhase_CoopLeaseReturn, guest: the frames and the kismet state are on the host. An action its player confirmed
// after acting asks for the token again.
static function SendRelease()
{
	local array<byte> Params;

	default.bLease = false;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.LeaseEpoch, Params);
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
static function bool MayCommit(XComGameStateContext_Ability Context, XComGameState_Unit Unit, CoopTacticalRuleset R)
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
		`log("commit allowed: player" @ Me @ "holds the token:" @ Context.InputContext.AbilityTemplateName @ "of unit" @ Unit.ObjectID,, 'CoopShared');
		return true;
	}
	if (class'CoopRole'.static.IsHost() && default.bTurnActive && default.Holder == NOBODY && default.Phase == PHASE_FREE
		&& default.Queue.Length == 0 && R.IsInState('TurnPhase_UnitActions'))
	{
		GrantLocal();
		default.bActed = true;
		`log("commit allowed: player 0 took the free token:" @ Context.InputContext.AbilityTemplateName @ "of unit" @ Unit.ObjectID,, 'CoopShared');
		return true;
	}
	KeepPending(Context);
	`log("commit held: player" @ Me @ "waits for the token (holder" @ default.Holder $ "):" @ Context.InputContext.AbilityTemplateName
		@ "of unit" @ Unit.ObjectID @ "on" @ Context.InputContext.PrimaryTarget.ObjectID,, 'CoopShared');
	if (!LocalHolds(R))
	{
		RequestToken();
	}
	return false;
}

static function NotYourSoldier(int Mover)
{
	local string Text;

	Text = class'CoopRoster'.static.ShortName(Mover) @ "moves this soldier";
	if (class'CoopRoster'.default.Toasts.Find('Text', Text) == INDEX_NONE)
	{
		class'CoopRoster'.static.Toast(Text);
	}
}

// The confirmed action, to re-issue once the token comes: the ability, its user, its target and target locations, and
// a move's destination (its path is built again then, from the world of that moment).
static function KeepPending(XComGameStateContext_Ability Context)
{
	local TTile Tile;
	local int Last;

	default.bPending = true;
	default.PendingAbility = Context.InputContext.AbilityRef.ObjectID;
	default.PendingSource = Context.InputContext.SourceObject.ObjectID;
	default.PendingTarget = Context.InputContext.PrimaryTarget.ObjectID;
	default.PendingLocations = Context.InputContext.TargetLocations;
	default.bPendingMove = Context.InputContext.MovementPaths.Length > 0 && Context.InputContext.MovementPaths[0].MovementTiles.Length > 0;
	if (default.bPendingMove)
	{
		Last = Context.InputContext.MovementPaths[0].MovementTiles.Length - 1;
		Tile = Context.InputContext.MovementPaths[0].MovementTiles[Last];
		default.PendingX = Tile.X;
		default.PendingY = Tile.Y;
		default.PendingZ = Tile.Z;
	}
}

// The kept action, now that this machine holds the token: built again from the rules of this moment, so its rolls are
// this machine's. An action that is no longer possible is dropped, and the token goes back.
static function FirePending(CoopTacticalRuleset R)
{
	local XComGameState_Unit Unit;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local array<TTile> Path;
	local TTile Tile;
	local int i, TargetIndex;
	local bool bFound;
	local string Why;

	default.bPending = false;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(default.PendingSource));
	if (Unit == none || !Unit.IsAlive() || !R.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
	{
		Why = "its unit is gone";
	}
	else
	{
		foreach Cache.AvailableActions(Action)
		{
			if (Action.AbilityObjectRef.ObjectID == default.PendingAbility)
			{
				bFound = Action.AvailableCode == 'AA_Success';
				break;
			}
		}
		if (!bFound)
		{
			Why = "the ability is not available";
		}
	}
	TargetIndex = -1;
	if (Why == "" && default.bPendingMove)
	{
		Tile.X = default.PendingX;
		Tile.Y = default.PendingY;
		Tile.Z = default.PendingZ;
		if (XGUnit(Unit.GetVisualizer()) != none)
		{
			XGUnit(Unit.GetVisualizer()).m_kReachableTilesCache.UpdateTileCacheIfNeeded();
			XGUnit(Unit.GetVisualizer()).m_kReachableTilesCache.BuildPathToTile(Tile, Path);
		}
		if (Path.Length < 2)
		{
			Why = "its destination cannot be reached";
		}
		TargetIndex = 0;
	}
	else if (Why == "")
	{
		for (i = 0; i < Action.AvailableTargets.Length; i++)
		{
			if (Action.AvailableTargets[i].PrimaryTarget.ObjectID == default.PendingTarget)
			{
				TargetIndex = i;
				break;
			}
		}
		if (TargetIndex < 0 && default.PendingTarget > 0)
		{
			Why = "its target is not available";
		}
		else if (TargetIndex < 0 && Action.AvailableTargets.Length > 0)
		{
			TargetIndex = 0;
		}
	}
	if (Why != "" || !class'XComGameStateContext_Ability'.static.ActivateAbility(Action, TargetIndex, default.PendingLocations,, Path))
	{
		`log("kept action dropped: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource @ "("
			$ (Why != "" ? Why : "the game refused it") $ ")",, 'CoopShared');
		class'CoopRoster'.static.Toast("Your action is no longer possible");
		if (class'CoopRole'.static.IsHost())
		{
			ReleaseLocal("its action was no longer possible");
		}
		else
		{
			R.ReturnLease("its action was no longer possible");
		}
		return;
	}
	`log("kept action re-issued: ability" @ default.PendingAbility @ "of unit" @ default.PendingSource @ "on" @ default.PendingTarget,, 'CoopShared');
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
	if (class'CoopRole'.static.IsHost())
	{
		if (!TakeRequest(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
		{
			Refused("the host refused it");
		}
		Broadcast();
		return;
	}
	SendSlotCommand("CoopTokenRequest", class'CoopRole'.static.LocalSlot());
	`log("token requested by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
}

// This machine's request ends without a grant: nothing is asked or kept any more.
static function Refused(string Why)
{
	default.bRequested = false;
	default.bSeenQueued = false;
	`log("token request ended (" $ Why $ ")" $ (default.bPending ? ": the kept action is dropped" : ""),, 'CoopShared');
	default.bPending = false;
}

// Host: the queue was emptied; the host's own request, if any, went with it.
static function EndLocalRequest(string Why)
{
	if (default.bRequested || default.bPending)
	{
		Refused(Why);
	}
}

// The End Turn button (CoopTacticalController.PerformEndTurn) in a shared turn: the player is ready, and asks for
// nothing.
static function PressReady()
{
	local CoopTacticalRuleset R;

	R = Rules();
	if (default.bRequested || default.bPending)
	{
		Refused("this player is ready");
	}
	if (class'CoopRole'.static.IsHost())
	{
		MarkReady(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		Broadcast();
		return;
	}
	SendSlotCommand("CoopReady", class'CoopRole'.static.LocalSlot());
	`log("ready sent by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
	if (default.bLease && R != none && R.IsInState('TurnPhase_UnitActions'))
	{
		R.ReturnLease("ready");
	}
}

// CoopTacticalRuleset.SharedTick on a machine that watches: the "CoopShown" answer (guest), and the look-only input.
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
	if (bCaughtUp && default.bTurnActive && !default.bLookOnly)
	{
		CoopTacticalController(R.GetALocalPlayerController()).LookOnly(true);
		default.bLookOnly = true;
		`log("look-only input on at frame" @ (Frames() - 1),, 'CoopShared');
	}
	else if ((!bCaughtUp || !default.bTurnActive) && default.bLookOnly)
	{
		default.bLookOnly = false;
		if (R.IsInState('PerformingReplay'))
		{
			CoopTacticalController(R.GetALocalPlayerController()).LookOnly(false);
		}
		`log("look-only input off at frame" @ (Frames() - 1),, 'CoopShared');
	}
}

static function SendShown(int ShowEpochValue)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ShowEpochValue, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopShown", Params);
	`log("shown frames up to" @ (Frames() - 1) @ "(query" @ ShowEpochValue $ ")",, 'CoopShared');
}

// The status line in a shared turn ("" outside one).
static function string StatusText()
{
	local int Me;
	local string Ready;
	local int Slot;

	if (!class'CoopTactical'.static.SharedTurns() || !default.bTurnActive)
	{
		return "";
	}
	Me = class'CoopRole'.static.LocalSlot();
	foreach default.ReadySlots(Slot)
	{
		Ready $= (Ready == "" ? "" : ", ") $ (Slot == Me ? "you" : class'CoopRoster'.static.ShortName(Slot));
	}
	return "Shared turn:" @ (default.Holder == NOBODY ? "anyone may act."
		: (default.Holder == Me ? "you act." : class'CoopRoster'.static.ShortName(default.Holder) @ "acts."))
		$ (default.Queue.Find(Me) != INDEX_NONE ? " Your action is next." : "")
		$ (Ready != "" ? " Ready:" @ Ready $ "." : "");
}

// One line with the token's state on this machine, for the test logs (@sharedstate).
static function string Describe()
{
	return "shared state: active=" $ class'CoopHarness'.static.BoolStr(default.bTurnActive) @ "holder=" $ default.Holder
		@ "phase=" $ default.Phase @ "queue=" $ SlotList(default.Queue) @ "ready=" $ SlotList(default.ReadySlots)
		@ "lease=" $ class'CoopHarness'.static.BoolStr(default.bLease) @ "requested=" $ class'CoopHarness'.static.BoolStr(default.bRequested)
		@ "pending=" $ class'CoopHarness'.static.BoolStr(default.bPending) @ "lookonly=" $ class'CoopHarness'.static.BoolStr(default.bLookOnly)
		@ "frames=" $ Frames();
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local CoopTacticalRuleset R;
	local int Slot, Value, InitiativeID, Index;

	if (Left(Command, 9) != "CoopToken" && Command != "CoopShowQuery" && Command != "CoopShown" && Command != "CoopReady")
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
		if (Command == "CoopTokenRequest")
		{
			if (!TakeRequest(Slot))
			{
				SendSlotCommand("CoopTokenRefused", Slot);
			}
			Broadcast();
		}
		else if (Command == "CoopTokenRelease")
		{
			Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
			if (default.Holder != Slot || Value != default.Epoch || !R.IsInState('PerformingReplay'))
			{
				`log("shared turn: release by player" @ Slot @ "of grant" @ Value @ "ignored (holder" @ default.Holder
					@ "grant" @ default.Epoch $ ")",, 'CoopShared');
				return;
			}
			`log("shared turn: player" @ Slot @ "returns the token (grant" @ Value $ ")",, 'CoopShared');
			default.ReleasedSlot = Slot;
		}
		else if (Command == "CoopShown")
		{
			Value = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
			if (Value == default.ShowEpoch)
			{
				default.ShownMissing.RemoveItem(Slot);
			}
		}
		else if (Command == "CoopReady")
		{
			MarkReady(Slot);
			Broadcast();
		}
		return;
	}
	if (Command == "CoopTokenState")
	{
		TakeState(RawParams);
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (Command == "CoopShowQuery")
	{
		default.AskedShow = Slot;
	}
	else if (Command == "CoopTokenRefused" && Slot == class'CoopRole'.static.LocalSlot())
	{
		Refused("the host refused it");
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
		`log("token granted (grant" @ Value $ "): taking the turn at initiative" @ InitiativeID @ "index" @ Index,, 'CoopShared');
		R.TakeLease(InitiativeID, Index);
	}
}

// Guest, "CoopTokenState"(active, holder, phase, queue..., ready...). A request that the host's queue named once and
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
	Me = class'CoopRole'.static.LocalSlot();
	if (!default.bTurnActive && (default.bRequested || default.bPending))
	{
		Refused("the shared turn ended");
	}
	else if (default.Queue.Find(Me) != INDEX_NONE)
	{
		default.bSeenQueued = default.bRequested;
	}
	else if (default.bRequested && default.bSeenQueued && default.Holder != Me)
	{
		Refused("the host's queue no longer holds it");
	}
}

defaultproperties
{
	TokenIdleSeconds=15
	ShownWaitSeconds=30
}
