//---------------------------------------------------------------------------------------
//  FILE:    CoopHeartbeat.uc
//  PURPOSE: Notices a partner whose game froze or vanished without closing its connection, in about half a minute.
//           The engine notices it only after InitialConnectTimeout (XComEngine.ini), which outlasts the longest
//           story movie.
//           Every BeatSeconds a machine with partners sends "CoopBeat"(slot, phase): the host to its guests, a guest
//           to its host. The phase names what blocks the sender's game: a story movie (CoopNarrativeMgr), a map load
//           (a guest's trip, CoopRoster.GuestLoading; the host's load of a save, UIScreenListener_CoopPauseMenu), or
//           the apply of a large history (the last mark of a transfer, CoopTacticalNet). Begin sends a beat at
//           once; the blocking work starts ANNOUNCE_LEAD later, after the network manager's next tick sent it.
//           A partner silent for SilenceSeconds is gone, unless it announced a phase less than that phase's bound
//           ago (Bound). The host closes a gone guest's connection (CoopRole.CloseConnection), and the roll call
//           that follows starts the drop wait (CoopDropWait). A guest whose host is gone leaves the connection and
//           reconnects behind the "host left" screen (CoopLink.DropHost).
//           A machine that was blocked itself heard nothing meanwhile: its partners' silence counts from its next
//           tick (BLOCKED_SECONDS).
//           The status line shows a partner's announced movie, and on a guest the host's load (Line).
//           A plain Object (delegates on the network manager must not point at Actors); the state lives in class
//           defaults.
//---------------------------------------------------------------------------------------
class CoopHeartbeat extends Object config(CoopCampaign);

const PHASE_NONE = 0;
const PHASE_CUTSCENE = 1;
const PHASE_LOADING = 2;
const PHASE_APPLYING = 3;
const ANNOUNCE_LEAD = 0.5;      // seconds: the network manager sends a queued command at its next tick
const BLOCKED_SECONDS = 5;      // a gap this long between two ticks of this machine: its own game was blocked
const LATE_BEAT_SECONDS = 6;    // a beat this long after the one before it goes to the log

var config int BeatSeconds;
var config int SilenceSeconds;
var config int CutsceneSeconds;
var config int LoadingSeconds;
var config int ApplyingSeconds;
var config int ApplyAnnouncePieces;
var config int HoldCutsceneSeconds;

// runtime state (config only so the defaults may be written)
var config bool bInited;
var config int MyPhase;          // what blocks this game now or next (PHASE_*)
var config int MyPhaseAt;        // clock seconds when it began
var config int SentAt;           // clock seconds of the last beat sent
var config int TickAt;           // clock seconds of this machine's last tick; 0 = none yet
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
	}
	return "nothing";
}

// This game blocks next for Phase. True when partners heard it: the caller gives the beat ANNOUNCE_LEAD to leave.
static function bool Begin(int Phase)
{
	default.MyPhase = Phase;
	default.MyPhaseAt = class'CoopDropWait'.static.Clock();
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

// A partner last heard SinceBeat seconds ago, with Phase announced SincePhase seconds ago, is gone.
static function bool IsGone(int SinceBeat, int Phase, int SincePhase)
{
	return SinceBeat > default.SilenceSeconds && (Phase == PHASE_NONE || SincePhase > Bound(Phase));
}

// CoopLink.Tick, every second.
static function Tick()
{
	local int Now, Gap, i;

	Now = class'CoopDropWait'.static.Clock();
	Gap = default.TickAt == 0 ? 0 : class'CoopDropWait'.static.Since(default.TickAt);
	default.TickAt = Now;
	if (Gap >= BLOCKED_SECONDS)
	{
		for (i = 0; i < default.Slots.Length; i++)
		{
			default.HeardAt[i] = Now;
		}
		if (HasPartners())
		{
			`log("heartbeat: this game was blocked for" @ Gap @ "s: the partners' silence counts from now",, 'CoopHeartbeat');
		}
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

// The status line: a partner's announced movie, and on a guest the host's load ("" when none).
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
		if (default.Phases[i] == PHASE_CUTSCENE)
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
