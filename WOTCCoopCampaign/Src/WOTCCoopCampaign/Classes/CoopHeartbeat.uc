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
//           One way only: a guest whose sends stop reaching the host while the host's still arrive (live game
//           2026-12-05: nothing of the guest's arrived after its presence, the host's beats came on for 25 s until the
//           host closed it, and the guest waited for an ack with nothing on screen). Each beat carries its number, and
//           the host's beat carries the number of the last beat it heard from each guest. A guest whose oldest beat
//           the host has not heard is DeafSeconds old, while the host's beats come on time, leaves the connection and
//           reconnects (CheckDeaf), with a line on the "host left" screen and the status line. A phase of either
//           game, a block of this game, a host beat after a gap and this game's own paced transfer (its beats wait
//           behind it, CoopHistoryPacer) restart that count. The host keeps the guest until its own SilenceSeconds,
//           and holds its soldiers in the drop wait as for any drop.
//           The status line shows a partner whose game stopped answering for LATE_BEAT_SECONDS (Late), and on a guest
//           the host's load (Line). A partner's story movie plays on this machine too (CoopSharedMovie).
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
const MAX_UNHEARD = 256;        // guest: beats kept while the host has not heard them (the oldest stays)
const DEAF_REASON = "lost contact with you";    // after the host's name: the screen's words (the log says why)

var config int BeatSeconds;
var config int SilenceSeconds;
var config int DeafSeconds;      // guest: the host has not heard this game's oldest beat for this long, while its own beats come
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
var config array<int> Numbers;   // host: the number of each guest's last beat heard (its beats carry it back)
var config int BeatNumber;       // the number of this game's last beat
var config array<int> Unheard;   // guest: the numbers of its beats the host has not reported as heard, oldest first
var config array<int> UnheardAt; // clock seconds each of them left
var config int DeafFrom;         // guest: the count of the host's deafness starts no earlier than this (CheckDeaf)
var config string DeafWaitWhy;   // guest: why the count waits while the host has not heard a beat, as last logged (CheckDeaf)
var config int IgnoreSlot;       // host, test harness (@ignorebeats): beats of this guest go unheard
var config int IgnoreFrom;
var config int IgnoreSeconds;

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

// "CoopBeat"(slot, phase, number, heard): heard is the host's report on each guest (HeardText; "" from a guest).
static function Send()
{
	local array<byte> Params;

	default.BeatNumber++;
	// the host's slot is 0, as AssignedSlot is on the host
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.AssignedSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.MyPhase, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.BeatNumber, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(OnGuest() ? "" : HeardText(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBeat", Params);
	default.SentAt = class'CoopDropWait'.static.Clock();
	if (OnGuest() && class'CoopRole'.default.AssignedSlot > 0)
	{
		if (default.Unheard.Length >= MAX_UNHEARD)
		{
			default.Unheard.Remove(1, 1);
			default.UnheardAt.Remove(1, 1);
		}
		default.Unheard.AddItem(default.BeatNumber);
		default.UnheardAt.AddItem(default.SentAt);
		class'CoopQuietLink'.static.BeatSent(default.BeatNumber);
	}
}

// Host: for each guest, the number of the last beat heard from it, the highest order number of it applied (CoopLedger),
// the count of its history pieces the engine took in and those that wait for the rest of their history
// (CoopQuietLink.PiecesOf, PiecesWaitingOf): "slot:number:echo:pieces:waiting,...".
static function string HeardText()
{
	local string S;
	local int i;

	for (i = 0; i < default.Slots.Length; i++)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(default.Slots[i]) != INDEX_NONE)
		{
			S $= (S == "" ? "" : ",") $ default.Slots[i] $ ":" $ default.Numbers[i] $ ":"
				$ class'CoopLedger'.static.EchoFor(default.Slots[i]) $ ":" $ class'CoopQuietLink'.static.PiecesOf(default.Slots[i])
				$ ":" $ class'CoopQuietLink'.static.PiecesWaitingOf(default.Slots[i]);
		}
	}
	return S;
}

// The number HeardList ("slot:number:echo,...") gives for Slot; -1 when it names no such slot.
static function int HeardNumber(string HeardList, int Slot)
{
	return HeardField(HeardList, Slot, 1);
}

// The order number the host echoes for Slot (CoopLedger); -1 when HeardList names no such slot.
static function int EchoNumber(string HeardList, int Slot)
{
	return HeardField(HeardList, Slot, 2);
}

static function int HeardField(string HeardList, int Slot, int Field)
{
	local array<string> Items, Pair;
	local int i;

	ParseStringIntoArray(HeardList, Items, ",", true);
	for (i = 0; i < Items.Length; i++)
	{
		ParseStringIntoArray(Items[i], Pair, ":", false);
		if (Pair.Length > Field && int(Pair[0]) == Slot)
		{
			return int(Pair[Field]);
		}
	}
	return -1;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, Phase, Number;
	local string HeardList;

	if (Command == "CoopBeat")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Phase = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (RawParams.Length >= 4)
		{
			Number = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		}
		if (RawParams.Length > 0)
		{
			HeardList = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		}
		Heard(Slot, Phase, Number, HeardList);
	}
}

// A beat of the player in Slot (Number: its number; HeardList: the host's report of the guests' beats). The host hears
// only the guests it counts as connected: a guest it dropped is heard again once its hello gives it its slot back. A
// beat of a guest it does not count as connected goes to the log: a game that wakes after its drop sends on the
// connection the host closed.
static function Heard(int Slot, int Phase, optional int Number, optional string HeardList)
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
	else if (Slot == default.IgnoreSlot && class'CoopDropWait'.static.Since(default.IgnoreFrom) < default.IgnoreSeconds)
	{
		return;
	}
	if (!OnGuest())
	{
		class'CoopQuietLink'.static.HostHeard(Slot);
	}
	i = Track(Slot);
	if (Number > 0)
	{
		default.Numbers[i] = Number;
	}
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
	if (OnGuest())
	{
		class'CoopLedger'.static.Echoed(EchoNumber(HeardList, class'CoopRole'.default.AssignedSlot));
		class'CoopQuietLink'.static.HostBeat(HeardNumber(HeardList, class'CoopRole'.default.AssignedSlot),
			HeardField(HeardList, class'CoopRole'.default.AssignedSlot, 3), HeardField(HeardList, class'CoopRole'.default.AssignedSlot, 4));
		CheckDeaf(HeardList, Gap);
	}
}

// Guest, at each beat of the host: the beats of this game the host reports as heard leave Unheard. The oldest one
// left, DeafSeconds old while the host's beats come on time, has not reached the host: what this game sends is lost on
// the way, though the host's sends arrive. This game leaves the connection and reconnects (DropHost), long before the
// host's SilenceSeconds. No count while the host does not report this game (it does not count it as connected yet),
// after a gap in its beats (HostGap: its game was blocked, and its report may predate the beats it holds), while a
// phase of either game runs, and while this game's paced transfer holds its beats (CoopHistoryPacer) and the host still
// answers its batches: a transfer with no answer for DeafSeconds holds the count no more, so a link lost one way during
// a transfer is caught as well. The count starts again after each of them. In a running mission the quiet link counts
// faster and rejoins without a drop (CoopQuietLink.HostBeat); this count waits.
static function CheckDeaf(string HeardList, int HostGap)
{
	local int Last, Age;
	local string Why;

	Last = HeardNumber(HeardList, class'CoopRole'.default.AssignedSlot);
	while (Last >= 0 && default.Unheard.Length > 0 && default.Unheard[0] <= Last)
	{
		default.Unheard.Remove(0, 1);
		default.UnheardAt.Remove(0, 1);
	}
	if (class'CoopQuietLink'.static.InMission())
	{
		default.DeafFrom = class'CoopDropWait'.static.Clock();
		return;
	}
	Why = DeafWaitReason(Last, HostGap);
	if (Why != "")
	{
		// once per reason, and only while a beat goes unheard: a wait that hides a deaf host shows in the log
		if (Why != default.DeafWaitWhy && default.Unheard.Length > 0
			&& class'CoopDropWait'.static.Since(default.UnheardAt[0]) >= LATE_BEAT_SECONDS)
		{
			default.DeafWaitWhy = Why;
			`log("heartbeat: the host has not heard beat" @ default.Unheard[0] @ "of this game for"
				@ class'CoopDropWait'.static.Since(default.UnheardAt[0]) @ "s; the count to leave waits:" @ Why,, 'CoopHeartbeat');
		}
		default.DeafFrom = class'CoopDropWait'.static.Clock();
		return;
	}
	default.DeafWaitWhy = "";
	if (default.Unheard.Length == 0)
	{
		return;
	}
	Age = Min(class'CoopDropWait'.static.Since(default.UnheardAt[0]), class'CoopDropWait'.static.Since(default.DeafFrom));
	if (Age < default.DeafSeconds)
	{
		return;
	}
	`log("heartbeat: the host has not heard this game for" @ Age @ "s while its beats arrive (last heard beat" @ Last
		$ ", this game's" @ default.BeatNumber $ "): leaving the connection",, 'CoopHeartbeat');
	Forget(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	class'CoopLink'.static.DropHost(class'CoopMissionLoading'.const.LEFT_HERE,
		class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) @ DEAF_REASON);
}

// CheckDeaf: why the count of the host's deafness does not run now ("" = it runs).
static function string DeafWaitReason(int Last, int HostGap)
{
	if (Last < 0)
	{
		return "the host does not report this game";
	}
	if (HostGap >= LATE_BEAT_SECONDS)
	{
		return "the host's beat came" @ HostGap @ "s after the one before";
	}
	if (class'CoopRole'.default.AssignedSlot <= 0)
	{
		return "this game has no player slot";
	}
	if (class'CoopLink'.default.bReconnecting || class'CoopLink'.default.bTearDownPending)
	{
		return "the connection is being left or made again";
	}
	if (default.MyPhase != PHASE_NONE || Covered())
	{
		return "a phase of this game runs";
	}
	if (Busy(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
	{
		return "a phase of the host's game runs";
	}
	// the beats wait behind the batch in flight, so the host hears them late; an answer to a mark shows it hears this game
	if (class'CoopHistoryPacer'.static.Active() && class'CoopHistoryPacer'.static.SinceProgress() < default.DeafSeconds)
	{
		return "this game's paced transfer holds its beats";
	}
	return "";
}

// Test harness ("@ignorebeats SLOT SECONDS"): the host hears no beat of player SLOT for SECONDS, or until SLOT connects
// again (Reset), as if the sends of its connection were lost on the way.
static function IgnoreBeats(string Args)
{
	local array<string> Parts;

	Parts = SplitString(Args, " ", true);
	default.IgnoreSlot = Parts.Length > 0 ? int(Parts[0]) : 1;
	default.IgnoreFrom = class'CoopDropWait'.static.Clock();
	default.IgnoreSeconds = Parts.Length > 1 ? int(Parts[1]) : 60;
	`log("heartbeat: beats of player" @ default.IgnoreSlot @ "go unheard for" @ default.IgnoreSeconds @ "s",, 'CoopHeartbeat');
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
		default.Numbers.AddItem(0);
	}
	return i;
}

// Host (CoopRole.SlotConnected): a game has Slot now. Its silence counts from now, and no phase of the slot's earlier
// game holds.
static function Reset(int Slot)
{
	Forget(Slot);
	Track(Slot);
	if (Slot == default.IgnoreSlot)
	{
		default.IgnoreFrom = 0;    // @ignorebeats loses the sends of one connection
	}
}

// Guest (CoopLink.GuestJoined): the host gave this game its slot. The host's silence counts from now; a phase heard on
// this connection before the slot holds (the host can start a movie as a guest connects).
static function HostJoined()
{
	local int i;

	i = Track(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	default.HeardAt[i] = class'CoopDropWait'.static.Clock();
	default.TickAt = class'CoopDropWait'.static.Clock();    // the time without a host (the main menu) was no block
	default.Unheard.Length = 0;    // beats of an earlier connection never reach this host
	default.UnheardAt.Length = 0;
	default.DeafFrom = default.TickAt;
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
		default.Numbers.Remove(i, 1);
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

// Guest: the host announced a whole history send (PHASE_SENDING), and its bound has not passed. The host writes it
// ANNOUNCE_LEAD or more later and says the phase is over once it has (CoopTacticalNet.SendAnnounced).
static function bool HostSending()
{
	local int i;

	i = default.Slots.Find(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	return i != INDEX_NONE && default.Phases[i] == PHASE_SENDING && Busy(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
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
			class'CoopLink'.static.DropHost(class'CoopMissionLoading'.const.LEFT_HERE, "Your game stopped responding");
			return true;
		}
		for (i = 0; i < default.Slots.Length; i++)
		{
			default.HeardAt[i] = Now;
		}
		default.DeafFrom = Now;    // the beats it did not send meanwhile are no sign of a deaf host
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
	class'CoopLink'.static.DropHost(class'CoopMissionLoading'.const.LEFT_SILENT,
		class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) @ "stopped responding");
}

// The status line: a partner whose game stopped answering (Late), and on a guest the host's load ("" when none). A
// partner's story movie plays here too (CoopSharedMovie); on the Avenger the row of a player who watches one alone says
// it (CoopActivity.PhaseText).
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
		if (Late(default.Slots[i]))
		{
			S $= (S == "" ? "" : "<br/>") $ class'CoopRoster'.static.DisplayName(default.Slots[i]) @ "is not responding.";
			continue;
		}
		if (!Busy(default.Slots[i]) || (!OnGuest()
			&& class'CoopRole'.default.ConnectedSlots.Find(default.Slots[i]) == INDEX_NONE))
		{
			continue;
		}
		if (default.Phases[i] == PHASE_LOADING && default.Slots[i] == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			S $= (S == "" ? "" : "<br/>") $ class'CoopRoster'.static.DisplayName(default.Slots[i]) @ "is loading.";
		}
	}
	return S;
}

// A partner whose last beat is LATE_BEAT_SECONDS old while it announced nothing that blocks its game (Busy): its game
// stopped answering. The status line says so (Line), and a guest's loading screen offers Stop waiting
// (CoopMissionLoading.StopLabel), long before SilenceSeconds counts it as gone: a frozen partner showed nothing for 25 s.
// No judgement while this game itself was blocked (its last tick is BLOCKED_SECONDS old: it heard nothing meanwhile,
// CheckOwnBlock) or reconnects; on the host, only for a connected guest.
static function bool Late(int Slot)
{
	local int i;

	i = default.Slots.Find(Slot);
	if (i == INDEX_NONE || !HasPartners() || Busy(Slot) || class'CoopLink'.default.bReconnecting || default.TickAt == 0
		|| class'CoopQuietLink'.static.Rejoining()
		|| class'CoopQuietLink'.static.Held(Slot)
		|| class'CoopDropWait'.static.Since(default.TickAt) >= BLOCKED_SECONDS)
	{
		return false;
	}
	if (!OnGuest() && class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		return false;
	}
	return class'CoopDropWait'.static.Since(default.HeardAt[i]) >= LATE_BEAT_SECONDS;
}
