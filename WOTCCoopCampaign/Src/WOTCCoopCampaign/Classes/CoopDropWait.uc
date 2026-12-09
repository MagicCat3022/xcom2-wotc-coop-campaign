//---------------------------------------------------------------------------------------
//  FILE:    CoopDropWait.uc
//  PURPOSE: Host, in a mission: which guest plays its own soldiers, and the wait for a guest who is away.
//           Two waits, and neither has a time limit: a wait lasts until its guest watches the mission or the host ends
//           it with its button (CoopWaitPanel, or the same action on the Co-op screen, CoopLobbyScreen). Nothing hands a
//           guest's soldiers to the host by itself (the user's rule, 2026-12-06: "there should be no timer on players
//           losing their soldiers").
//           The launch wait: from the host's map load (a mission build, a transfer to the next map, a loaded save) or a
//           guest's accepted join, until that guest watches the mission; the host ends it with Start without <name>.
//           The drop wait: a guest who watched this mission ("CoopWatching" arrived) and whose connection closes
//           (CoopRole's roll call); the host ends it with Take over now. While a guest is awaited its group's turn
//           waits for it (CoopTacticalRuleset: TurnPhase_CoopAwait, or the turn it dropped in, which the host keeps
//           watching); the other groups and the aliens play on until that turn comes. In a shared turn the guest counts
//           as ready (CoopSharedTurn.Waited): its soldiers hold position and the others may end the turn. A wait ends
//           when the guest watches the mission again: it is connected, its map is
//           loaded ("CoopLoaded") and its ruleset watches the turns ("CoopWatching"). A guest that only reconnected or
//           acknowledged the mission history is still loading, and a turn handed to it then would arrive before its
//           ruleset can take it. Take over now or Start without them leaves that guest's soldiers to the host until
//           the guest watches the mission again.
//           A guest that drops again before it watches the mission again stays in the wait it has, its time away
//           counted from the wait's start. A guest that reconnects after its wait ended gets the launch wait, as any
//           guest joining the running mission. A guest that left from its pause menu (CoopLeaving) gets no wait: the
//           host plays its soldiers at once. A transfer to the next map or a restart keeps every wait and every guest
//           the host plays for (Reset with bKeepAway): on the new map (ResumeAway) a guest away at the map change is
//           still awaited, in the wait it had and with its time away counted from that wait's start, and the guests
//           connected at the build get the launch wait. The mission's end drops every wait, and so does a loaded save,
//           which then awaits every soldier owner (AwaitSoldierOwners).
//           In both turn modes the first turn of a map the host built waits for every guest on its way to that map, and
//           so does an XCom turn whose begin splits a squad nobody owns (OnItsWay, CoopTacticalRuleset.StartHoldKind,
//           TurnPhase_CoopStartHold): a guest in a wait that is connected and does not watch the mission yet, or that has
//           not come back since the map's build while CoopLink still waits for the build's guests. A guest whose
//           connection closes in its wait is away: the turn goes on, its soldiers hold.
//           The host sends the waits to the guests ("CoopAwayState", with each guest's time away) and tells everyone
//           what happened to a guest or its turn ("CoopDropNote"): its return once it watches the mission after a drop
//           wait or after the host played its soldiers ("<name> is back"), and how a wait ended. CoopStatusLine shows
//           the waits with the time the guest has been away ("Bob dropped 2:31 ago. Their soldiers wait for them.");
//           CoopRoster shows an awaited guest as reconnecting, with no toast of its own: the box and these notes tell
//           where the guest is.
//---------------------------------------------------------------------------------------
class CoopDropWait extends Object config(CoopCampaign);

const MAX_PLAYERS = 4;
const RESEND_SECONDS = 5;
const SEEN_SECONDS = 15;     // guest: a wait state older than this is the host's last word before it left
const NEVER_SECONDS = 43200; // Since of the time 0 ("never set"): older than any wait or limit

const PHASE_RECONNECTING = 1;    // drop wait, the guest's connection is closed
const PHASE_LOADING = 2;         // drop wait, connected, the mission is not loaded and watched yet
const PHASE_LAUNCH = 3;          // launch wait

const KIND_LAUNCH = 1;
const KIND_DROP = 2;

const NOTE_TURN_RESTARTS = 2;    // that guest is back: its turn starts again now
const NOTE_TAKEN = 3;            // the host pressed Take over now
const NOTE_STARTED = 6;          // the host pressed Start without them
const NOTE_LEFT = 7;             // the guest left from its pause menu
const NOTE_BACK = 9;             // the guest watches the mission again after a drop wait or after the host played its soldiers

var config bool bInited;
// host, by slot
var config array<int> Awaited;       // 1 while the guest's soldiers wait for it; no time limit ends it
var config array<int> AwaySince;     // wall clock (CoopMissionLoading.ClockSeconds) the wait began: the guest's time away
var config array<int> AwaitKind;     // KIND_LAUNCH or KIND_DROP
var config array<int> Watching;      // 1 once the guest's ruleset watches this mission ("CoopWatching")
var config array<int> MissionAcked;  // 1 once the guest acknowledged a whole history of this mission since it took its slot (CoopTacticalNet)
var config array<int> Leaving;       // 1 once the guest said it leaves (CoopLeaving), until its connection closes
var config array<int> TakenOver;     // 1 while the host plays the guest's soldiers in its place (TakeOver, a leave from the pause menu), until the guest watches the mission again
var config array<int> Carried;       // 1 while the guest's wait goes on to the next map of this mission (Reset with bKeepAway), until that map is up (ResumeAway)
var config array<int> Rejoined;      // 1 once the guest's game was connected in its wait (Await, SlotJoined): it came back since the map's build
var config int HostTurnSlot;         // the guest whose group the host plays right now (-1 = none): it stays the host's turn
var config string LastSent;
var config int SentAt;
var config float StartedWithoutAt;     // CoopLink.Now() when Start without them ended CoopLink's wait for the mission's guests
var config float StartedWithoutAfter;  // seconds that wait had run then
// guest: the host's waits as last received
var config array<int> SeenSlots, SeenPhases, SeenGone;
var config int SeenAt;

static function Init()
{
	local CoopDropWait Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.HostTurnSlot = -1;
	Listener = new class'CoopDropWait';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

static function int Clock()
{
	return class'CoopMissionLoading'.static.ClockSeconds();
}

// Seconds from the wall clock At to now (past midnight too). At == 0 is a time that never happened: it is
// NEVER_SECONDS old. Folding it would read the time of day as an age, negative after noon.
static function int Since(int At)
{
	local int Seconds;

	if (At == 0)
	{
		return NEVER_SECONDS;
	}
	Seconds = Clock() - At;
	if (Seconds < -43200)
	{
		Seconds += 86400;
	}
	else if (Seconds > 43200)
	{
		Seconds -= 86400;
	}
	return Seconds;
}

// "2:31"; "1:02:31" from an hour on.
static function string MinSec(int Seconds)
{
	local int Minutes;

	Seconds = Max(0, Seconds);
	Minutes = Seconds / 60;
	if (Minutes >= 60)
	{
		return (Minutes / 60) $ ":" $ (Minutes % 60 < 10 ? "0" : "") $ (Minutes % 60) $ ":" $ (Seconds % 60 < 10 ? "0" : "") $ (Seconds % 60);
	}
	return Minutes $ ":" $ (Seconds % 60 < 10 ? "0" : "") $ (Seconds % 60);
}

static function Arrays()
{
	if (default.Awaited.Length < MAX_PLAYERS)
	{
		default.Awaited.Length = MAX_PLAYERS;
		default.AwaySince.Length = MAX_PLAYERS;
		default.AwaitKind.Length = MAX_PLAYERS;
		default.Watching.Length = MAX_PLAYERS;
		default.MissionAcked.Length = MAX_PLAYERS;
		default.Leaving.Length = MAX_PLAYERS;
		default.TakenOver.Length = MAX_PLAYERS;
		default.Carried.Length = MAX_PLAYERS;
		default.Rejoined.Length = MAX_PLAYERS;
	}
}

static function bool ValidSlot(int Slot)
{
	return Slot > class'XComGameState_CoopCampaign'.const.SLOT_HOST && Slot < MAX_PLAYERS;
}

static function bool IsAwaited(int Slot)
{
	return ValidSlot(Slot) && Slot < default.Awaited.Length && default.Awaited[Slot] != 0;
}

static function bool AnyAwaited()
{
	local int Slot;

	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (IsAwaited(Slot))
		{
			return true;
		}
	}
	return false;
}

// Host: a wait goes on to the new map of a transfer or a restart that is not up yet (Reset with bKeepAway; ResumeAway).
static function bool AnyCarried()
{
	local int Slot;

	for (Slot = 1; Slot < MAX_PLAYERS && Slot < default.Carried.Length; Slot++)
	{
		if (default.Carried[Slot] != 0)
		{
			return true;
		}
	}
	return false;
}

static function bool InDropWait(int Slot)
{
	return IsAwaited(Slot) && default.AwaitKind[Slot] == KIND_DROP;
}

// Host: the host plays the guest's soldiers until the guest watches the mission again (TakeOver, a leave from the pause
// menu).
static function bool HostPlaysFor(int Slot)
{
	return ValidSlot(Slot) && Slot < default.TakenOver.Length && default.TakenOver[Slot] != 0;
}

// Seconds the guest in Slot has been away: since its wait began.
static function int GoneFor(int Slot)
{
	return Max(0, Since(default.AwaySince[Slot]));
}

// What this machine knows of a wait for the guest in Slot, as Lines shows it: its phase and the seconds the guest has
// been away. The host has the waits themselves; a guest has the host's last word on them ("CoopAwayState") while it is
// fresh, plus the time since it came. False when nobody waits for that guest.
static function bool WaitOf(int Slot, out int WaitPhase, out int Gone)
{
	local int i, Elapsed;

	if (!class'CoopRoster'.static.GuestSide())
	{
		if (!class'CoopLink'.default.bMissionRunning || !IsAwaited(Slot))
		{
			return false;
		}
		WaitPhase = Phase(Slot);
		Gone = GoneFor(Slot);
		return true;
	}
	Elapsed = Since(default.SeenAt);
	i = default.SeenSlots.Find(Slot);
	if (Elapsed > SEEN_SECONDS || !class'CoopSession'.static.IsConnected() || i == INDEX_NONE
		|| i >= default.SeenPhases.Length || i >= default.SeenGone.Length)
	{
		return false;
	}
	WaitPhase = default.SeenPhases[i];
	Gone = Max(0, default.SeenGone[i] + Elapsed);
	return true;
}

// Host: the guest watches this mission: connected, its map loaded ("CoopLoaded" after its "CoopLoading") and its
// ruleset watching the turns ("CoopWatching").
static function bool IsReady(int Slot)
{
	if (!ValidSlot(Slot) || class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		return false;
	}
	if (Slot >= default.Watching.Length || default.Watching[Slot] == 0)
	{
		return false;
	}
	return Slot >= class'CoopRoster'.default.LoadingFlags.Length || class'CoopRoster'.default.LoadingFlags[Slot] == 0;
}

// Host: why the guest in Slot holds the XCom turn that waits for it (CoopTacticalRuleset.TurnPhase_CoopStartHold),
// "" when it does not. A guest in a wait that does not watch the mission yet holds it while it is connected (it loads
// the map), or while it has not come back since the map's build (Rejoined) and CoopLink still waits for the guests of
// that build (MissionSlots, until WaitUntil). Once its connection closes it is away (Q124): its soldiers hold and the turn
// goes on. The host's Start without them and Take over now end the wait, and so the hold. No timer of the hold's own.
static function string OnItsWay(int Slot)
{
	Arrays();
	if (!IsAwaited(Slot) || IsReady(Slot))
	{
		return "";
	}
	if (class'CoopRole'.static.LiveGuest(Slot))
	{
		return "connected, it loads the map" @ (default.Watching[Slot] != 0 ? "(watches the mission, its HUD is not up yet)" : "(does not watch the mission yet)");
	}
	// no time in the text: the hold logs each change of it (CoopTacticalRuleset.StartHoldLook)
	if (default.Rejoined[Slot] == 0 && default.AwaitKind[Slot] == KIND_LAUNCH && class'CoopLink'.default.MissionSlots.Find(Slot) != INDEX_NONE
		&& class'CoopLink'.default.WaitUntil >= class'CoopLink'.static.Now())
	{
		return "not back since the map's build, while the host waits for the build's guests (up to"
			@ Round(class'CoopLink'.default.WaitForGuestsSeconds) @ "s)";
	}
	return "";
}

// Host: why the guest in Slot no longer holds the first turn of this map (OnItsWay gives ""), for the hold's log.
static function string NotOnItsWay(int Slot)
{
	Arrays();
	if (IsReady(Slot))
	{
		return "it watches the mission";
	}
	if (!IsAwaited(Slot))
	{
		return HostPlaysFor(Slot) ? "the host ended its wait (Start without them, Take over now): the host plays its soldiers" : "its wait ended";
	}
	if (default.Rejoined[Slot] != 0 || default.AwaitKind[Slot] != KIND_LAUNCH)
	{
		return "its connection closed: it is away, its soldiers wait for it and the turn goes on";
	}
	if (class'CoopLink'.default.MissionSlots.Find(Slot) == INDEX_NONE)
	{
		return "it was not connected at the map's build: it is away, its soldiers wait for it";
	}
	return "the wait for the build's guests ended (" $ GuestWaitEnd() $ "): it is away, its soldiers wait for it";
}

// Host: the guest holds this mission's history: it loads the map or watches the mission.
static function bool HasMission(int Slot)
{
	return ValidSlot(Slot) && Slot < default.MissionAcked.Length && default.MissionAcked[Slot] != 0;
}

// Host (CoopTacticalNet): the guest acknowledged the mission send that awaited it.
static function NoteMissionAck(int Slot)
{
	if (ValidSlot(Slot))
	{
		Arrays();
		default.MissionAcked[Slot] = 1;
	}
}

static function int Phase(int Slot)
{
	if (default.AwaitKind[Slot] == KIND_LAUNCH)
	{
		return PHASE_LAUNCH;
	}
	if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		return PHASE_RECONNECTING;
	}
	return PHASE_LOADING;
}

// Host: the guest of this slot plays its soldiers. In a mission: while it watches the mission, and while its group
// waits for it; not in a turn the host has begun for that guest's group. With shared turns, a guest the host played
// for (TakenOver) plays again only once it watches the mission: one that reconnects gets the launch wait, and its
// soldiers stay with the host while it loads. A guest that is connected but still loads the mission does not play once
// its wait is over: the host plays its group until it watches. Elsewhere: while it is connected.
static function bool GuestPlays(int Slot)
{
	if (!class'CoopLink'.default.bMissionRunning)
	{
		return class'CoopRole'.default.ConnectedSlots.Find(Slot) != INDEX_NONE;
	}
	if (Slot == default.HostTurnSlot || (class'CoopTactical'.static.SharedTurns() && HostPlaysFor(Slot)))
	{
		return false;
	}
	return IsAwaited(Slot) || IsReady(Slot);
}

// Host: the guest's soldiers wait for it from now, with no time limit: until it watches the mission, or the host presses
// Take over now (a drop wait) or Start without them (a launch wait).
static function Await(int Slot, int Kind, string Why)
{
	if (!ValidSlot(Slot))
	{
		return;
	}
	Arrays();
	default.Awaited[Slot] = 1;
	default.AwaySince[Slot] = Clock();
	default.AwaitKind[Slot] = Kind;
	default.Watching[Slot] = 0;
	default.Rejoined[Slot] = class'CoopRole'.static.LiveGuest(Slot) ? 1 : 0;
	if (Kind == KIND_DROP)
	{
		`log("player" @ Slot @ Why $ ": its soldiers wait for it with no time limit, until it watches the mission again or the host presses Take over now",, 'CoopDropWait');
	}
	else
	{
		`log("player" @ Slot @ Why $ ": its soldiers wait for it with no time limit, until it watches the mission or the host presses Start without them",, 'CoopDropWait');
	}
}

// CoopRole.RollCallDone, host: a guest's connection closed. True when its soldiers wait for it; then everyone else hears
// that it dropped. A guest that watched this mission gets the drop wait. One that had not watched it since its last wait
// stays in that wait (a launch wait, or a drop wait it drops again in while it loads). One that said it leaves gets none.
static function bool GuestLeft(int Slot)
{
	local bool bWasWatching, bLeaving;

	if (!ValidSlot(Slot))
	{
		return false;
	}
	Arrays();
	bWasWatching = default.Watching[Slot] != 0;
	bLeaving = default.Leaving[Slot] != 0;
	default.Watching[Slot] = 0;
	default.Leaving[Slot] = 0;
	if (!class'CoopLink'.default.bMissionRunning || class'CoopRoster'.static.GuestSide())
	{
		return false;
	}
	if (bLeaving)
	{
		if (bWasWatching || IsAwaited(Slot))
		{
			default.Awaited[Slot] = 0;
			default.TakenOver[Slot] = 1;
			`log("player" @ Slot @ "left from its pause menu: the host plays its soldiers until it is back",, 'CoopDropWait');
			Note(NOTE_LEFT, Slot);
			Broadcast(true);
		}
		return false;
	}
	if (bWasWatching)
	{
		Await(Slot, KIND_DROP, "left the mission");
	}
	else if (InDropWait(Slot))
	{
		`log("player" @ Slot @ "left again before it watched the mission: its soldiers still wait for it, away"
			@ MinSec(GoneFor(Slot)),, 'CoopDropWait');
	}
	else if (IsAwaited(Slot))
	{
		`log("player" @ Slot @ "left before it loaded the mission: its soldiers still wait for it, away"
			@ MinSec(GoneFor(Slot)),, 'CoopDropWait');
	}
	else
	{
		return false;
	}
	return true;
}

// Host (CoopRole.SlotConnected): a game took this slot. It holds the mission's history only once it acknowledges one, and
// watches the mission only once it says so. Its soldiers wait for it from the join's acceptance (JoinAccepted), not from
// this call: the mod check can still refuse it.
static function SlotJoined(int Slot)
{
	if (!ValidSlot(Slot) || class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	Arrays();
	default.Watching[Slot] = 0;
	default.MissionAcked[Slot] = 0;
	default.Leaving[Slot] = 0;
	default.Rejoined[Slot] = 1;
}

// CoopJoin.AdmitGuest, host: the guest's join goes on (its mods matched, or the check is off). In a mission its soldiers
// wait for it until it watches the mission (a guest coming back is awaited already). A refused guest never gets here: it
// is no player, and nobody waits for it.
static function JoinAccepted(int Slot)
{
	if (!ValidSlot(Slot) || class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	if (class'CoopLink'.default.bMissionRunning && !IsAwaited(Slot))
	{
		Arrays();
		Await(Slot, KIND_LAUNCH, "joined the running mission");
	}
}

// CoopJoin, host: a new player has this slot. The host played the soldiers for the slot's last player, and the new
// player watching the mission is not that player back.
static function NewPlayer(int Slot)
{
	if (ValidSlot(Slot))
	{
		Arrays();
		default.TakenOver[Slot] = 0;
	}
}

// CoopLink, host: the mission's map is up and the server open; these guests have yet to load the mission. A guest in a
// wait already (one carried over from the map before, ResumeAway) keeps that wait and its time away.
static function AwaitMissionGuests(array<int> Slots)
{
	local int Slot;

	foreach Slots(Slot)
	{
		if (IsAwaited(Slot))
		{
			`log("player" @ Slot @ "has to load the mission: it keeps the wait it has, away" @ MinSec(GoneFor(Slot)),, 'CoopDropWait');
			continue;
		}
		Await(Slot, KIND_LAUNCH, "has to load the mission");
	}
}

// CoopLink, host: the connection closes for a mission's build or its return, or a game was loaded; nobody waits on
// this map any more, and no guest has loaded the next one yet. Why: what made the reset, for the log line it writes when
// it drops a wait that ran or a guest the host played for (a reset right after a wait began dropped it once: CoopLink.
// HostMissionStart). bKeepAway: the map changes inside the mission (a transfer to the next map, a restart): each wait
// goes on to the new map (Carried, with its kind and its start) and the host still plays for the guests it played for.
// Dropping them there let the host play a dropped guest's soldiers on the new map at once (v0.2.8): only the host's
// buttons hand a guest's soldiers over.
static function Reset(optional string Why, optional bool bKeepAway)
{
	local string Dropped, Kept;
	local int Slot;

	Arrays();
	for (Slot = 0; Slot < MAX_PLAYERS; Slot++)
	{
		if (bKeepAway && (IsAwaited(Slot) || default.Carried[Slot] != 0))
		{
			if (IsAwaited(Slot))
			{
				Kept @= "player" @ Slot @ (default.AwaitKind[Slot] == KIND_DROP ? "drop wait" : "launch wait") @ "away" @ MinSec(GoneFor(Slot)) $ ",";
			}
			default.Carried[Slot] = 1;
		}
		else if (bKeepAway && default.TakenOver[Slot] != 0)
		{
			Kept @= "player" @ Slot @ "played by the host,";
		}
		else
		{
			if (IsAwaited(Slot) || default.Carried[Slot] != 0)
			{
				Dropped @= "player" @ Slot @ (default.AwaitKind[Slot] == KIND_DROP ? "drop wait" : "launch wait") $ ",";
			}
			else if (default.TakenOver[Slot] != 0)
			{
				Dropped @= "player" @ Slot @ "played by the host,";
			}
			default.Carried[Slot] = 0;
			default.TakenOver[Slot] = 0;
		}
		default.Awaited[Slot] = 0;
		default.Watching[Slot] = 0;
		default.MissionAcked[Slot] = 0;
		default.Rejoined[Slot] = 0;
	}
	default.HostTurnSlot = -1;
	default.LastSent = "";
	if (Dropped != "")
	{
		`log("waits reset (" $ (Why == "" ? "no mission runs" : Why) $ "): dropped" $ Left(Dropped, Len(Dropped) - 1),, 'CoopDropWait');
	}
	if (Kept != "")
	{
		`log("waits kept for the new map of this mission (" $ Why $ "):" $ Left(Kept, Len(Kept) - 1),, 'CoopDropWait');
	}
}

// CoopLink.HostMissionReady, host: the new map of a transfer or a restart is up. Each wait that ran when the map changed
// (Reset with bKeepAway) goes on with its kind and its guest's time away: the guest's soldiers wait for it on this map
// too, until it watches the mission or the host presses the wait's button.
static function ResumeAway()
{
	local int Slot;

	Arrays();
	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (default.Carried[Slot] == 0)
		{
			continue;
		}
		default.Carried[Slot] = 0;
		default.Awaited[Slot] = 1;
		default.Watching[Slot] = 0;
		if (default.AwaitKind[Slot] == KIND_DROP)
		{
			`log("player" @ Slot @ "dropped" @ MinSec(GoneFor(Slot)) @ "ago and is still away on the new map: its soldiers wait for it until it watches the mission again or the host presses Take over now",, 'CoopDropWait');
		}
		else
		{
			`log("player" @ Slot @ "has yet to load the mission on the new map, its wait began" @ MinSec(GoneFor(Slot)) @ "ago: its soldiers wait for it until it watches the mission or the host presses Start without them",, 'CoopDropWait');
		}
	}
}

// CoopLeaving, host: the guest said it leaves; its connection closes next.
static function NoteLeaving(int Slot)
{
	if (!ValidSlot(Slot))
	{
		return;
	}
	Arrays();
	default.Leaving[Slot] = 1;
	`log("player" @ Slot @ "said it leaves the game",, 'CoopDropWait');
}

// Host: the guest is back and watches the mission.
static function EndWait(int Slot)
{
	default.Awaited[Slot] = 0;
	`log("player" @ Slot @ "is back and has loaded the mission after" @ MinSec(Since(default.AwaySince[Slot])) $ ": it plays its soldiers again",, 'CoopDropWait');
	if (default.AwaitKind[Slot] == KIND_DROP || default.TakenOver[Slot] != 0)
	{
		Back(Slot);
	}
	WaitEnded(Slot);
}

// Host: the guest watches the mission again after its soldiers waited for it (a drop wait) or the host played them;
// everyone else hears that it is back. Not at a launch wait's end for a guest at the mission's start or a new player.
static function Back(int Slot)
{
	default.TakenOver[Slot] = 0;
	Note(NOTE_BACK, Slot);
}

// CoopLink.HostLoadedGame, host: a save made inside a mission was loaded. Its guests reconnect and load the mission;
// the guests whose groups are in the turn order are awaited, and with shared turns (one XCom group) the guests who
// own a living XCom soldier.
static function AwaitSoldierOwners()
{
	local XComGameState_BattleData BattleData;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<int> Slots;
	local int Slot;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none)
	{
		return;
	}
	foreach BattleData.PlayerTurnOrder(Ref)
	{
		Slot = class'CoopTactical'.static.GuestOfInitiative(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (ValidSlot(Slot) && Slots.Find(Slot) == INDEX_NONE)
		{
			Slots.AddItem(Slot);
		}
	}
	if (class'CoopTactical'.static.SharedTurns())
	{
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			Slot = class'CoopOwnership'.static.OwnerOf(Unit);
			if (Unit.GetTeam() == eTeam_XCom && Unit.IsAlive() && !Unit.bRemovedFromPlay && ValidSlot(Slot) && Slots.Find(Slot) == INDEX_NONE)
			{
				Slots.AddItem(Slot);
			}
		}
	}
	AwaitMissionGuests(Slots);
}

// Host: the host plays the guest's soldiers until the guest watches the mission again: the host pressed Take over now
// (Kind NOTE_TAKEN) or Start without them (NOTE_STARTED). No time limit ends a wait this way.
static function TakeOver(int Slot, int Kind)
{
	if (!IsAwaited(Slot))
	{
		return;
	}
	default.Awaited[Slot] = 0;
	default.TakenOver[Slot] = 1;
	if (Kind == NOTE_STARTED)
	{
		`log("player" @ Slot $ ": the host pressed Start without them after" @ MinSec(GoneFor(Slot)) $ "; the host plays its soldiers until it is back",, 'CoopDropWait');
	}
	else
	{
		`log("player" @ Slot $ ": the host pressed Take over now after" @ MinSec(GoneFor(Slot)) $ "; the host plays its soldiers until it is back",, 'CoopDropWait');
	}
	Note(Kind, Slot);
	WaitEnded(Slot);
}

// The Take over now button (CoopWaitPanel, or the Co-op screen's action): every drop wait.
static function TakeOverAll()
{
	local int Slot;

	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (InDropWait(Slot))
		{
			TakeOver(Slot, NOTE_TAKEN);
		}
	}
	Broadcast(true);
}

// The Start without them button (CoopWaitPanel, or the Co-op screen's action): every launch wait ends, and so does
// CoopLink's wait for the mission's guests.
static function StartWithoutAll()
{
	local int Slot;

	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (IsAwaited(Slot) && default.AwaitKind[Slot] == KIND_LAUNCH)
		{
			TakeOver(Slot, NOTE_STARTED);
		}
	}
	default.StartedWithoutAt = class'CoopLink'.static.Now();
	default.StartedWithoutAfter = default.StartedWithoutAt - class'CoopLink'.default.WaitUntil + class'CoopLink'.default.WaitForGuestsSeconds;
	class'CoopLink'.default.WaitUntil = default.StartedWithoutAt;
	Broadcast(true);
}

// The end of CoopLink's log line when its wait for the mission's guests ends: the seconds it ran and what ended it.
static function string GuestWaitEnd()
{
	if (class'CoopLink'.default.WaitUntil == default.StartedWithoutAt)
	{
		return Round(default.StartedWithoutAfter) @ "s: the host pressed Start without them";
	}
	return Round(class'CoopLink'.static.Now() - class'CoopLink'.default.WaitUntil + class'CoopLink'.default.WaitForGuestsSeconds)
		@ "s: the wait reached its time limit";
}

static function WaitEnded(int Slot)
{
	local CoopTacticalRuleset Rules;

	Rules = class'CoopSession'.static.InTactical() ? CoopTacticalRuleset(`TACTICALRULES) : none;
	if (Rules != none)
	{
		Rules.OnDropWaitEnded(Slot);
	}
}

// CoopLink.Tick, every second: a wait ends when its guest is ready, and a guest the host played for is back once it is
// ready; the guests hear the waits. No time limit ends a wait.
static function Tick()
{
	local int Slot;

	if (class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	if (!class'CoopLink'.default.bMissionRunning)
	{
		if (AnyAwaited())
		{
			Reset();
		}
		return;
	}
	Arrays();
	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (!IsAwaited(Slot))
		{
			if (default.TakenOver[Slot] != 0 && IsReady(Slot))
			{
				`log("player" @ Slot @ "watches the mission again: it plays its soldiers from its group's next turn",, 'CoopDropWait');
				Back(Slot);
			}
			continue;
		}
		if (IsReady(Slot))
		{
			EndWait(Slot);
		}
	}
	Broadcast(false);
}

// Host: "slot:phase:secondsAway" per awaited guest, joined with '|'.
static function string Encode(bool bTimes)
{
	local string S;
	local int Slot;

	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (IsAwaited(Slot))
		{
			S $= (S == "" ? "" : "|") $ Slot $ ":" $ Phase(Slot);
			if (bTimes)
			{
				S $= ":" $ GoneFor(Slot);
			}
		}
	}
	return S;
}

static function Broadcast(bool bNow)
{
	local array<byte> Params;
	local string Shape;

	if (!class'CoopSession'.static.IsConnected())
	{
		return;
	}
	Shape = Encode(false);
	if (!bNow && Shape == default.LastSent && (Shape == "" || Since(default.SentAt) < RESEND_SECONDS))
	{
		return;
	}
	default.LastSent = Shape;
	default.SentAt = Clock();
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Encode(true), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopAwayState", Params);
}

// Host: tell every machine (this one too) what happened to a guest's turn or soldiers.
static function Note(int Kind, int Slot)
{
	local array<byte> Params;

	ShowNote(Kind, Slot);
	if (class'CoopSession'.static.IsConnected())
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopDropNote", Params);
	}
}

// Host: the squad split between the players in a mission (CoopSquadSplit): every machine shows who plays whom.
static function NoteSquadSplit(string Text)
{
	local array<byte> Params;

	class'CoopRoster'.static.Toast(Text);
	if (class'CoopSession'.static.IsConnected())
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopSquadSplit", Params);
	}
}

static function ShowNote(int Kind, int Slot)
{
	local string Name;
	local bool bMine, bHost;

	Name = class'CoopRoster'.static.DisplayName(Slot);
	bMine = Slot == class'CoopRoster'.static.MySlot();
	bHost = !class'CoopRoster'.static.GuestSide();
	if (Kind == NOTE_BACK && !bMine)
	{
		class'CoopRoster'.static.PlayerNews(Slot, Name @ "is back");
	}
	else if (Kind == NOTE_TURN_RESTARTS && bMine)
	{
		class'CoopRoster'.static.PlayerNews(Slot, "You dropped. Your turn starts again.");
	}
	else if ((Kind == NOTE_TAKEN || Kind == NOTE_STARTED || Kind == NOTE_LEFT) && !bMine)
	{
		class'CoopRoster'.static.PlayerNews(Slot, Name @ (Kind == NOTE_LEFT ? "left:" : "is away:") @ (bHost ? "you play" : "the host plays") @ "for them");
	}
}

// Guest: its ruleset watches the mission it loaded (CoopTacticalRuleset.PerformingReplay). The host answers with the
// turn in progress (CoopTurnBanner.SendRunningTurn) and, with shared turns, the token's state (CoopSharedTurn.Broadcast).
static function SendWatching()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopWatching", Params);
	`log("told the host: watching the mission",, 'CoopDropWait');
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local array<string> Entries, Parts;
	local array<int> WasReconnecting;
	local string Entry;
	local int Slot, Kind, i;

	if (Command == "CoopWatching")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (!class'CoopRoster'.static.GuestSide() && ValidSlot(Slot))
		{
			if (!class'CoopRole'.static.LiveGuest(Slot))
			{
				`log("player" @ Slot $ "'s CoopWatching ignored: its connection is not live",, 'CoopDropWait');
				return;
			}
			Arrays();
			default.Watching[Slot] = 1;
			`log("player" @ Slot @ "watches the mission",, 'CoopDropWait');
			class'CoopTurnBanner'.static.SendRunningTurn(Slot);
			if (class'CoopTactical'.static.SharedTurns())
			{
				class'CoopSharedTurn'.static.Broadcast();
				class'CoopKeptOrder'.static.SendKnown();
			}
		}
	}
	else if (Command == "CoopDropNote")
	{
		Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRoster'.static.GuestSide())
		{
			ShowNote(Kind, Slot);
		}
	}
	else if (Command == "CoopSquadSplit")
	{
		if (class'CoopRoster'.static.GuestSide())
		{
			class'CoopRoster'.static.Toast(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
		}
	}
	else if (Command == "CoopAwayState" && class'CoopRoster'.static.GuestSide())
	{
		for (i = 0; i < default.SeenSlots.Length && i < default.SeenPhases.Length; i++)
		{
			if (default.SeenPhases[i] == PHASE_RECONNECTING)
			{
				WasReconnecting.AddItem(default.SeenSlots[i]);
			}
		}
		default.SeenSlots.Length = 0;
		default.SeenPhases.Length = 0;
		default.SeenGone.Length = 0;
		default.SeenAt = Clock();
		ParseStringIntoArray(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams), Entries, "|", true);
		foreach Entries(Entry)
		{
			ParseStringIntoArray(Entry, Parts, ":", false);
			if (Parts.Length >= 3)
			{
				default.SeenSlots.AddItem(int(Parts[0]));
				default.SeenPhases.AddItem(int(Parts[1]));
				default.SeenGone.AddItem(int(Parts[2]));
				// another guest's connection to the host closed
				if (int(Parts[1]) == PHASE_RECONNECTING && WasReconnecting.Find(int(Parts[0])) == INDEX_NONE
					&& int(Parts[0]) != class'CoopRoster'.static.MySlot())
				{
					class'CoopPresence'.static.PlayerLeft(int(Parts[0]));
				}
			}
		}
	}
}

// What this machine shows of the waits: one line per guest someone waits for.
static function string Lines()
{
	local string S;
	local int Slot, i, Elapsed;

	if (!class'CoopRoster'.static.GuestSide())
	{
		if (!class'CoopLink'.default.bMissionRunning)
		{
			return "";
		}
		for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
		{
			if (IsAwaited(Slot))
			{
				S $= (S == "" ? "" : "<br/>") $ Line(Slot, Phase(Slot), GoneFor(Slot));
			}
		}
		return S;
	}
	Elapsed = Since(default.SeenAt);
	if (Elapsed > SEEN_SECONDS || !class'CoopSession'.static.IsConnected())
	{
		return "";
	}
	for (i = 0; i < default.SeenSlots.Length; i++)
	{
		if (default.SeenSlots[i] != class'CoopRoster'.static.MySlot())
		{
			S $= (S == "" ? "" : "<br/>") $ Line(default.SeenSlots[i], default.SeenPhases[i], default.SeenGone[i] + Elapsed);
		}
	}
	return S;
}

// "Bob dropped 2:31 ago. Their soldiers wait for them." or "Bob is loading the mission (1:32 so far). Their soldiers wait
// for them.": what the guest does, how long it has been away, and that nobody plays its soldiers meanwhile. No time limit
// ends the wait: the host's buttons under the line do (CoopWaitPanel).
static function string Line(int Slot, int WaitPhase, int Gone)
{
	local string Name;

	Name = class'CoopRoster'.static.DisplayName(Slot);
	if (WaitPhase == PHASE_RECONNECTING)
	{
		return Name @ "dropped" @ MinSec(Gone) @ "ago. Their soldiers wait for them.";
	}
	return Name @ "is loading the mission (" $ MinSec(Gone) @ "so far). Their soldiers wait for them.";
}

// Host, in a mission: Take over now is up while a drop wait runs.
static function bool ShowTakeOver()
{
	return HostButtons(KIND_DROP);
}

// Host, in a mission: Start without them is up while a launch wait runs.
static function bool ShowStartWithout()
{
	return HostButtons(KIND_LAUNCH);
}

// The Start without button's text: it names the guest when one launch wait runs ("Start without Bob"), else "Start
// without them". bPlain: the name as it is, for a caller that escapes the text itself (the Co-op screen's action row);
// else escaped for Flash HTML.
static function string StartWithoutText(optional bool bPlain)
{
	local int Slot, Count, Only;

	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (IsAwaited(Slot) && default.AwaitKind[Slot] == KIND_LAUNCH)
		{
			Count++;
			Only = Slot;
		}
	}
	if (Count == 1 && bPlain)
	{
		return "Start without" @ class'CoopRoster'.static.ShortName(Only);
	}
	if (Count == 1)
	{
		return "Start without" @ class'CoopChat'.static.Escape(class'CoopRoster'.static.ShortName(Only));
	}
	return "Start without them";
}

static function bool HostButtons(int Kind)
{
	local int Slot;

	if (class'CoopRoster'.static.GuestSide() || !class'CoopLink'.default.bMissionRunning || !class'CoopSession'.static.InTactical())
	{
		return false;
	}
	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (IsAwaited(Slot) && default.AwaitKind[Slot] == Kind)
		{
			return true;
		}
	}
	return false;
}
