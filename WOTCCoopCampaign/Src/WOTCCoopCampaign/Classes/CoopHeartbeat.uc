//---------------------------------------------------------------------------------------
//  FILE:    CoopHeartbeat.uc
//  PURPOSE: Notices a partner whose game froze or vanished without closing its connection, in about half a minute.
//           The engine closes such a connection after InitialConnectTimeout (XComEngine.ini), which outlasts the
//           longest story movie, or sooner for a frozen guest, at a time of its own.
//           Every BeatSeconds a machine with partners sends "CoopBeat"(slot, phase): the host to its guests, a guest
//           to its host. The phase names what blocks the sender's game: a story movie (CoopNarrativeMgr), a map load
//           (a guest's trip, CoopRoster.GuestLoading; the host's load of a save, UIScreenListener_CoopPauseMenu), the
//           apply of a large history (the last mark of a transfer, CoopTacticalNet), or the host's send of a whole
//           history (CoopTacticalNet.Announce). Begin sends a beat at
//           once; the blocking work starts ANNOUNCE_LEAD later, after the network manager's next tick sent it.
//           A partner silent for SilenceSeconds is gone, unless it announced a phase less than that phase's bound
//           ago (Bound). The host closes a gone guest's connection (CoopRole.CloseConnection), and the roll call
//           that follows starts the drop wait (CoopDropWait). A guest whose host is gone leaves the connection and
//           reconnects behind the "host left" screen (CoopLink.DropHost).
//           A machine that was blocked itself heard nothing meanwhile: its partners' silence counts from its next
//           tick (BLOCKED_SECONDS). A guest that wakes from a block it did not announce, with its last beat long
//           enough ago that the host counts it as gone, drops the host and rejoins (CheckOwnBlock): what it sends
//           on a connection the host closed reaches the host anyway. HostLive gates what a guest sends.
//           The status line shows a partner's announced movie, and on a guest the host's load (Line).
//           A plain Object (delegates on the network manager must not point at Actors); the state lives in class
//           defaults.
//---------------------------------------------------------------------------------------
class CoopHeartbeat extends Object config(CoopCampaign);

const PHASE_NONE = 0;
const PHASE_CUTSCENE = 1;
const PHASE_LOADING = 2;
const PHASE_APPLYING = 3;
const PHASE_SENDING = 4;
const ANNOUNCE_LEAD = 0.5;      // seconds: the network manager sends a queued command at its next tick
const BLOCKED_SECONDS = 5;      // a gap this long between two ticks of this machine: its own game was blocked
// a woken guest drops the host when its last beat is this much short of SilenceSeconds: both games count whole
// seconds, and the first beat after the block leaves up to one tick later (CheckOwnBlock)
const WAKE_MARGIN = 2;
const LATE_BEAT_SECONDS = 6;    // a beat this long after the one before it goes to the log

var config int BeatSeconds;
var config int SilenceSeconds;
var config int CutsceneSeconds;
var config int LoadingSeconds;
var config int ApplyingSeconds;
var config int SendingSeconds;    // the longest whole-history send the partners wait for
var config int ApplyAnnouncePieces;
var config int HoldCutsceneSeconds;

// runtime state (config only so the defaults may be written)
var config bool bInited;
var config int MyPhase;          // what blocks this game now or next (PHASE_*)
var config int MyPhaseAt;        // clock seconds when it began
var config int SentAt;           // clock seconds of the last beat sent
var config int TickAt;           // clock seconds of this machine's last tick; 0 = none yet
var config int CoverPhase;       // the phase this game was in at the last check of its own block (CheckOwnBlock)
var config int CoverAt;          // when CoverPhase began (Clock)
var config bool bSendHeld;       // guest: the last HostLive was false (logs a change once)
var config array<int> Slots;     // the partners heard: the host's guests, or a guest's host (slot 0)
var config array<int> HeardAt;   // clock seconds of each partner's last beat
var config array<int> Phases;    // each partner's announced phase
var config array<int> PhaseAt;   // clock seconds when the partner announced it

static function Init()
{
	local CoopHeartbeat Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopHeartbeat';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// A guest: connected to a host, or holding the slot its host gave it (the slot goes with the connection, CoopJoin).
static function bool OnGuest()
{
	return class'CoopRole'.default.AssignedSlot > 0 || class'CoopRole'.static.IsGuest();
}

// The host with a guest, or a guest with a slot.
static function bool HasPartners()
{
	return OnGuest() ? class'CoopRole'.default.AssignedSlot > 0 : class'CoopRole'.default.ConnectedSlots.Length > 0;
}

static function int Bound(int Phase)
{
	switch (Phase)
	{
	case PHASE_CUTSCENE:
		return default.CutsceneSeconds;
	case PHASE_LOADING:
		return default.LoadingSeconds;
	case PHASE_APPLYING:
		return default.ApplyingSeconds;
	case PHASE_SENDING:
		return default.SendingSeconds;
	}
	return 0;
}

static function string PhaseName(int Phase)
{
	switch (Phase)
	{
	case PHASE_CUTSCENE:
		return "a cutscene";
	case PHASE_LOADING:
		return "a map load";
	case PHASE_APPLYING:
		return "a history apply";
	case PHASE_SENDING:
		return "a history send";
	}
	return "nothing";
}

// This game blocks next for Phase. True when partners heard it: the caller gives the beat ANNOUNCE_LEAD to leave.
static function bool Begin(int Phase)
{
	CheckOwnBlock();    // a block that just ended is judged before this phase can cover it
	default.MyPhase = Phase;
	default.MyPhaseAt = class'CoopDropWait'.static.Clock();
	default.CoverPhase = Phase;
	default.CoverAt = default.MyPhaseAt;
	if (!HasPartners())
	{
		return false;
	}
	`log("heartbeat: told the partners:" @ PhaseName(Phase),, 'CoopHeartbeat');
	Send();
	return true;
}

static function End(int Phase)
{
	if (default.MyPhase != Phase)
	{
		return;
	}
	default.MyPhase = PHASE_NONE;
	if (HasPartners())
	{
		`log("heartbeat: told the partners:" @ PhaseName(Phase) @ "is over",, 'CoopHeartbeat');
		Send();
	}
}

static function Send()
{
	local array<byte> Params;

	// the host's slot is 0, as AssignedSlot is on the host
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.AssignedSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.MyPhase, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBeat", Params);
	default.SentAt = class'CoopDropWait'.static.Clock();
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot;

	if (Command == "CoopBeat")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Heard(Slot, class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams));
	}
}

// A beat of the player in Slot. The host hears only the guests it counts as connected: a guest it dropped is heard
// again once its hello gives it its slot back. A beat of a guest it does not count as connected goes to the log: a
// game that wakes after its drop sends on the connection the host closed.
static function Heard(int Slot, int Phase)
{
	local int i, Gap;

	if (OnGuest())
	{
		if (Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			return;
		}
	}
	else if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		`log("heartbeat: ignored a beat of player" @ Slot $ ": no connection of this game holds its slot",, 'CoopHeartbeat');
		return;
	}
	i = Track(Slot);
	Gap = class'CoopDropWait'.static.Since(default.HeardAt[i]);
	if (Gap >= LATE_BEAT_SECONDS)
	{
		`log("heartbeat: player" @ Slot @ "beat again after" @ Gap @ "s",, 'CoopHeartbeat');
	}
	default.HeardAt[i] = class'CoopDropWait'.static.Clock();
	if (default.Phases[i] != Phase)
	{
		`log("heartbeat: player" @ Slot $ ":" @ (Phase == PHASE_NONE ? PhaseName(default.Phases[i]) @ "is over" : PhaseName(Phase)),, 'CoopHeartbeat');
		default.Phases[i] = Phase;
		default.PhaseAt[i] = default.HeardAt[i];
	}
}

// The index of Slot's entry; a new entry counts as heard now.
static function int Track(int Slot)
{
	local int i;

	i = default.Slots.Find(Slot);
	if (i == INDEX_NONE)
	{
		i = default.Slots.Length;
		default.Slots.AddItem(Slot);
		default.HeardAt.AddItem(class'CoopDropWait'.static.Clock());
		default.Phases.AddItem(PHASE_NONE);
		default.PhaseAt.AddItem(0);
	}
	return i;
}

// Host (CoopRole.SlotConnected): a game has Slot now. Its silence counts from now, and no phase of the slot's earlier
// game holds.
static function Reset(int Slot)
{
	Forget(Slot);
	Track(Slot);
}

// Guest (CoopLink.GuestJoined): the host gave this game its slot. The host's silence counts from now; a phase heard on
// this connection before the slot holds (the host can start a movie as a guest connects).
static function HostJoined()
{
	local int i;

	i = Track(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	default.HeardAt[i] = class'CoopDropWait'.static.Clock();
	default.TickAt = class'CoopDropWait'.static.Clock();    // the time without a host (the main menu) was no block
	Send();    // the host counts this game's silence from its slot: SentAt starts here (CheckOwnBlock)
}

static function Forget(int Slot)
{
	local int i;

	i = default.Slots.Find(Slot);
	if (i != INDEX_NONE)
	{
		default.Slots.Remove(i, 1);
		default.HeardAt.Remove(i, 1);
		default.Phases.Remove(i, 1);
		default.PhaseAt.Remove(i, 1);
	}
}

// The player in Slot announced a phase that has not reached its bound: its game is blocked and cannot answer.
static function bool Busy(int Slot)
{
	local int i;

	i = default.Slots.Find(Slot);
	return i != INDEX_NONE && default.Phases[i] != PHASE_NONE
		&& class'CoopDropWait'.static.Since(default.PhaseAt[i]) <= Bound(default.Phases[i]);
}

// The partner in Slot announced a story movie, and its bound has not passed.
static function bool InCutscene(int Slot)
{
	local int i;

	i = default.Slots.Find(Slot);
	return i != INDEX_NONE && default.Phases[i] == PHASE_CUTSCENE && Busy(Slot);
}

// A partner last heard SinceBeat seconds ago, with Phase announced SincePhase seconds ago, is gone.
static function bool IsGone(int SinceBeat, int Phase, int SincePhase)
{
	return SinceBeat > default.SilenceSeconds && (Phase == PHASE_NONE || SincePhase > Bound(Phase));
}

// This game's own block, judged by the first of Tick, HostLive and Begin to run after it. A game that was blocked
// heard nothing meanwhile, so its partners' silence counts from now. A guest is the exception. If its block was not a
// phase it announced (Covered), and its last beat left SilenceSeconds - WAKE_MARGIN ago or more, the host counts it
// as gone and has closed its connection, or closes it before this game's next beat arrives. Then the guest leaves the
// connection itself and rejoins: what it sends on a closed connection reaches the host anyway (run _4qvq_sy: commands
// of a guest frozen 28 s came in up to 40 s after the host closed it). True when this game left.
static function bool CheckOwnBlock()
{
	local int Now, Gap, Unsent, i;

	Now = class'CoopDropWait'.static.Clock();
	Gap = default.TickAt == 0 ? 0 : class'CoopDropWait'.static.Since(default.TickAt);
	default.TickAt = Now;
	if (Gap >= BLOCKED_SECONDS)
	{
		Unsent = class'CoopDropWait'.static.Since(default.SentAt);
		if (OnGuest() && HasPartners()
			&& default.Slots.Find(class'XComGameState_CoopCampaign'.const.SLOT_HOST) != INDEX_NONE
			&& !Covered() && Unsent >= default.SilenceSeconds - WAKE_MARGIN
			&& !class'CoopLink'.default.bReconnecting && !class'CoopLink'.default.bTearDownPending)
		{
			`log("heartbeat: this game was blocked for" @ Gap @ "s with no phase announced; the host heard nothing for"
				@ Unsent @ "s: leaving the connection",, 'CoopHeartbeat');
			Forget(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
			default.CoverPhase = PHASE_NONE;
			class'CoopLink'.static.DropHost();
			return true;
		}
		for (i = 0; i < default.Slots.Length; i++)
		{
			default.HeardAt[i] = Now;
		}
		if (HasPartners())
		{
			`log("heartbeat: this game was blocked for" @ Gap @ "s: the partners' silence counts from now",, 'CoopHeartbeat');
		}
	}
	default.CoverPhase = default.MyPhase;
	default.CoverAt = default.MyPhaseAt;
	return false;
}

// The block that just ended was a phase this game announced, within that phase's bound: the partners waited for it.
// This mirrors the host's IsGone, which counts a busy partner as gone only past the bound.
static function bool Covered()
{
	return default.CoverPhase != PHASE_NONE
		&& class'CoopDropWait'.static.Since(default.CoverAt) <= Bound(default.CoverPhase);
}

// Guest: the host still counts this game as present, so what it sends now is applied by a host that hears this game.
// A host that heard nothing from this game for SilenceSeconds closes its connection. The silence each game counts can
// differ by a beat interval and a second (beats every BeatSeconds, whole-second clocks), so past
// SilenceSeconds - BeatSeconds - 1 (22 s) of the host's own silence this game cannot tell. The host applies merges and
// histories before the mod sees them, also on a connection it closed. True on the host.
static function bool HostLive()
{
	local int i;
	local bool bLive;

	if (!OnGuest())
	{
		return true;
	}
	CheckOwnBlock();
	if (class'CoopLink'.default.bReconnecting || class'CoopLink'.default.bTearDownPending)
	{
		bLive = false;
	}
	else
	{
		i = default.Slots.Find(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		bLive = i == INDEX_NONE || Busy(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			|| class'CoopDropWait'.static.Since(default.HeardAt[i]) <= default.SilenceSeconds - default.BeatSeconds - 1;
	}
	if (bLive == default.bSendHeld)
	{
		default.bSendHeld = !bLive;
		`log(bLive ? "heartbeat: the host is heard again: sends go out" : "heartbeat: sends wait: the host may count this game as gone",, 'CoopHeartbeat');
	}
	return bLive;
}

// CoopLink.Tick, every second.
static function Tick()
{
	local int Gap;

	if (CheckOwnBlock())
	{
		return;
	}
	if (default.MyPhase != PHASE_NONE && class'CoopDropWait'.static.Since(default.MyPhaseAt) > Bound(default.MyPhase))
	{
		`log("heartbeat:" @ PhaseName(default.MyPhase) @ "reached its bound of" @ Bound(default.MyPhase) @ "s",, 'CoopHeartbeat');
		default.MyPhase = PHASE_NONE;
	}
	if (!HasPartners())
	{
		return;
	}
	Gap = class'CoopDropWait'.static.Since(default.SentAt);
	if (Gap >= default.BeatSeconds || Gap < 0)
	{
		Send();
	}
	Watch();
}

// The partners that are gone: a guest's host, or the host's guests while no roll call decides who is there.
static function Watch()
{
	local array<int> Lost;
	local int Slot, i;

	if (OnGuest())
	{
		i = Track(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
		if (GoneAt(i))
		{
			HostGone(i);
		}
		return;
	}
	if (class'CoopRole'.default.RollToken != 0)
	{
		return;
	}
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (GoneAt(Track(Slot)))
		{
			Lost.AddItem(Slot);
		}
	}
	foreach Lost(Slot)
	{
		GuestGone(Slot);
	}
}

static function bool GoneAt(int i)
{
	return IsGone(class'CoopDropWait'.static.Since(default.HeardAt[i]), default.Phases[i],
		class'CoopDropWait'.static.Since(default.PhaseAt[i]));
}

static function string Silence(int i)
{
	return class'CoopDropWait'.static.Since(default.HeardAt[i]) @ "s"
		$ (default.Phases[i] == PHASE_NONE ? "" : ", after" @ PhaseName(default.Phases[i]) @ "announced"
			@ class'CoopDropWait'.static.Since(default.PhaseAt[i]) @ "s ago");
}

// Host: the guest's connection closes as the engine closes one. No entry holds its hello's nonce: a roll call finds
// out whether it is there.
static function GuestGone(int Slot)
{
	local int i;

	`log("heartbeat: no word from player" @ Slot @ "for" @ Silence(default.Slots.Find(Slot)) $ ": closing its connection",, 'CoopHeartbeat');
	Forget(Slot);
	for (i = `XCOMNETMANAGER.Connections.Length - 1; i >= 0; i--)
	{
		if (class'CoopJoin'.static.ConnectionSlot(i) == Slot)
		{
			class'CoopRole'.static.CloseConnection(i);
			return;
		}
	}
	class'CoopRole'.static.RollCall();
}

static function HostGone(int i)
{
	`log("heartbeat: no word from the host for" @ Silence(i) $ ": leaving the connection",, 'CoopHeartbeat');
	Forget(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	class'CoopLink'.static.DropHost();
}

// The status line: a partner's announced movie in a mission (on the Avenger the player's row in the co-op panel says it:
// CoopActivity.PhaseText), and on a guest the host's load ("" when none).
static function string Line()
{
	local string S;
	local int i;

	if (!HasPartners())
	{
		return "";
	}
	for (i = 0; i < default.Slots.Length; i++)
	{
		if (!Busy(default.Slots[i]) || (!OnGuest()
			&& class'CoopRole'.default.ConnectedSlots.Find(default.Slots[i]) == INDEX_NONE))
		{
			continue;
		}
		if (default.Phases[i] == PHASE_CUTSCENE && class'CoopSession'.static.InTactical())
		{
			S $= (S == "" ? "" : "<br/>") $ class'CoopRoster'.static.DisplayName(default.Slots[i]) @ "is watching a cutscene.";
		}
		else if (default.Phases[i] == PHASE_LOADING && default.Slots[i] == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			S $= (S == "" ? "" : "<br/>") $ class'CoopRoster'.static.DisplayName(default.Slots[i]) @ "is loading.";
		}
	}
	return S;
}
