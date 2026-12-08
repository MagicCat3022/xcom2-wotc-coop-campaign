//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalNet.uc
//  PURPOSE: Network side of missions (CoopTacticalRuleset, draft). A plain Object: the
//           network manager outlives maps, delegates bound to an Actor (the ruleset) would
//           keep the old World alive.
//           Entering a mission (guests watch from the start):
//             host, first unit-actions phase: SendHistory, wait for "CoopMissionHistoryAck"
//             guest: full history received -> "CoopMissionHistoryAck"
//             host: ack -> "CoopLoadMission" (sent after the ack: commands can overtake history)
//             guest: "CoopLoadMission" -> CoopTactical.bEnterMissionWatching, open the mission map
//                    (BattleData.m_strMapCommand, as the MPLoadTacticalMap console command does)
//           Handoff during the mission:
//             partial history received -> "CoopHistoryAck" to the sender
//             "CoopHistoryAck"(slot) -> ruleset.OnHistoryAck(slot); "CoopSwitchTurn"(sender, slot, initiative, index, flags) -> ruleset.OnSwitchTurn
//           3-4 players (guests connect only to the host): the host waits for the mission ack of every guest that has yet
//           to load the map, forwards a guest's partial history to all guests, and forwards a guest-to-guest switch only
//           after every guest acknowledged the forwarded frames (a guest outside the mission with
//           "CoopMissionHistoryAck"); the host plays the group of a guest that has left.
//           Whole and relayed histories leave through CoopHistoryPacer, which hands a large one to the
//           connection in batches ("CoopHistoryMark" / "CoopHistoryMarkAck").
//           A whole send replaces the base the host applies a partial history on: while one is announced or on its way
//           ("CoopWholeNext"), a guest sends its turn frames as its whole history (WholeInstead). When the host's engine
//           still refuses a guest's partial history, it asks every connection for the whole one, and only the guest whose
//           frames wait for an ack answers (AnswerHistoryRequest).
//---------------------------------------------------------------------------------------
class CoopTacticalNet extends Object config(CoopCampaign);

var config bool bInited;               // config only so the default may be written
// Host: the guest slots whose "CoopMissionHistoryAck" is still missing (-1 = any guest). By slot, not a count:
// a guest that leaves between the send and its ack must not leave the host waiting for an ack that never
// comes (run guestrestart-20261113-121530: player 3 quit as the campaign went out, player 2 acknowledged,
// the count stayed at 1 and player 2 never got "CoopEnterAvenger").
var config array<int> MissionAckSlots;     // mission history sent
var config bool bRelayPending;         // host: a guest's partial history to forward on the next tick
var config bool bRelayDeferred;        // host: a guest holds the shared-turn token and its partial histories wait for its release (see RelayGuestFrames)
var config bool bHandoffResendPending; // host: its handoff's partial history was dropped; the whole history goes out on the next tick
var config bool bPartialIsWhole;
var config array<byte> SavedBase;           // copy of the network manager's BaseHistoryData (see KeepBase; runtime, never saved)
var config float SavedBaseAt;           // guest: the next partial history stands in for a whole one
var config array<int> CampaignAckSlots;    // campaign history sent after a mission or a join
var config array<int> RelayAckSlots;      // host: a guest's partial history was relayed to all guests, acks missing (by slot)
var config int PendingSwitchSlot;      // host: a guest's "CoopSwitchTurn" waiting until the relay is acknowledged (-1 = none)
var config int PendingSwitchInitiative, PendingSwitchIndex, PendingSwitchFlags;   // the rest of that switch
var config string HeldSend;            // host: "campaign" or "mission" waiting for CoopJoin.AllConnectionsApproved ("" = none)
var config array<string> AnnouncedKinds;   // host: whole-history sends told to the partners, still to go (SendAnnounced)
var config float AnnouncedAt;              // when the first of them was told (CoopLink.Now)
var config bool bWrote;                    // host: a whole history went out on this map (WroteAgo)
var config float WroteAt;                  // CoopLink.Now of that write
var config int TestAckHoldSeconds;    // test hook (@holdack): the next partial history's ack waits this long
var config bool bTestMissingMap;     // test hook (@missingmap): the next mission loaded as a watcher names a map no game has
var config int HeldAckDueAt;          // wall clock that held ack goes out (CoopMissionLoading.ClockSeconds; 0 = none)
var config int TestMarkHoldSeconds;  // test hook (@holdmark): the answer to the next history mark waits this long
var config int HeldMark;             // that mark
var config int HeldMarkDueAt;        // wall clock its answer goes out (CoopMissionLoading.ClockSeconds; 0 = none)
var config bool bWholeDue;           // guest: the host wrote a whole history ("CoopWholeNext") that has not arrived here
var config bool bFramesUnacked;      // guest: its turn frames went to the host and the host's ack has not come

static function Init()
{
	local CoopTacticalNet Net;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.PendingSwitchSlot = -1;
	Net = new class'CoopTacticalNet';
	`XCOMNETMANAGER.AddReceiveHistoryDelegate(Net.OnReceiveHistory);
	`XCOMNETMANAGER.AddReceivePartialHistoryDelegate(Net.OnReceivePartialHistory);
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Net.OnRemoteCommand);
}

static function Send(string Command)
{
	local array<byte> Params;

	Params.Length = 0;
	`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
}

// "your turn" for the machine playing TargetSlot (every connection receives it).
// It names the initiative (object id, turn-order index, interrupt flags) that machine begins, and the sender's slot.
static function SendSwitchTurn(int TargetSlot, int InitiativeID, int Index, int Flags)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(TargetSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(InitiativeID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Flags, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSwitchTurn", Params);
}

// A machine's turn frames go out (a partial history, or on a guest the whole history: WholeInstead), after Command if one
// is given. A guest whose host may count it as gone sends nothing and gets false (CoopHeartbeat.HostLive): its caller
// waits and tries again. The caller logs and hands the queue to the pacer (CoopHistoryPacer.TakeOver).
static function bool SendTurnFrames(string Command, optional array<byte> Params)
{
	if (!class'CoopHeartbeat'.static.HostLive())
	{
		return false;
	}
	if (Command != "")
	{
		`XCOMNETMANAGER.SendRemoteCommand(Command, Params);
	}
	if (class'CoopRole'.static.IsGuest())
	{
		class'CoopLedger'.static.Frames(`XCOMHISTORY.GetNumGameStates());    // its number goes ahead of the history's pieces
		class'CoopLedger'.static.KeepFrameBase();
	}
	if (WholeInstead())
	{
		`XCOMNETMANAGER.SendHistory(`XCOMHISTORY, `XEVENTMGR);
	}
	else
	{
		`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	}
	if (class'CoopRole'.static.IsGuest())
	{
		class'CoopLedger'.static.FramesSent();
		default.bFramesUnacked = true;
	}
	return true;
}

// Guest: its turn frames go to the host as this game's whole history while the host sends a whole history of its own.
// The host's network manager applies a partial history only on the history data it sent last (BaseHistoryData), and a
// whole send replaces that data on the host before this game has it. A partial history built here before the host's
// history arrives carries the old base: the host's engine refuses it ("Base size mismatch") and asks every connection
// for its whole history (OnSendError_RequestNewHistory; runs 20261207-042911 and -054118 of test_relay_rejoin, where
// player 1 ended its turn while the host sent player 2, who rejoined, the mission history). The whole history holds this
// game's frames on top of the host's, and the host takes it in place of a partial one (OnReceiveHistory). Waiting for
// the host's history would lose them: a whole history read here replaces the history this game holds.
static function bool WholeInstead()
{
	if (!class'CoopRole'.static.IsGuest())
	{
		return false;
	}
	if (default.bWholeDue)
	{
		`log("turn frames go to the host as this game's whole history: the host's whole history is on its way here, and a partial history built before it does not apply on the host ("
			$ `XCOMHISTORY.GetNumGameStates() @ "frames)",, 'CoopHandoff');
		return true;
	}
	if (class'CoopHeartbeat'.static.HostSending())
	{
		`log("turn frames go to the host as this game's whole history: the host announced a whole history send, and a partial history built before it does not apply on the host ("
			$ `XCOMHISTORY.GetNumGameStates() @ "frames)",, 'CoopHandoff');
		return true;
	}
	return false;
}

// Guest (OnSendError_RequestNewHistory): the host's engine could not apply a partial history and asked for the whole
// one. That command reaches every connection, and each guest's engine queued its whole history before this runs: in
// runs 20261207-042911 and -054118 player 2, on the main menu with no history yet, sent 0 frames, and the host read them
// in place of its own history and crashed (XCom2.exe+0xd8c13b, a unit state of none in the visibility update). Only the
// guest whose turn frames wait for the host's ack sent the partial history the host refused: it keeps its answer, which
// holds those frames, and the pacer takes it. Every other guest takes its answer out of the queue.
static function AnswerHistoryRequest()
{
	local XComGameStateNetworkManager NetMgr;
	local int First, Pieces;

	NetMgr = `XCOMNETMANAGER;
	if (default.bFramesUnacked)
	{
		`log("the host could not apply this game's turn frames and asked for its whole history: it goes out ("
			$ `XCOMHISTORY.GetNumGameStates() @ "frames)",, 'CoopHandoff');
		class'CoopHistoryPacer'.static.TakeOver();
		return;
	}
	First = QueuedHistoryStart(NetMgr.OutGameData);
	Pieces = First >= 0 ? NetMgr.OutGameData.Length - First : 0;
	if (Pieces > 0)
	{
		NetMgr.OutGameData.Remove(First, Pieces);
	}
	`log("the host asked every game for its whole history after a partial history this game did not send: this game's answer leaves the queue ("
		$ Pieces @ "pieces," @ `XCOMHISTORY.GetNumGameStates() @ "frames)",, 'CoopHandoff');
}

// The first piece of the whole history queued last: the pieces from it to the end of Queue are that history's
// (BunchOffset counts the bytes before a piece in its item). -1 when Queue does not end with a whole history.
static function int QueuedHistoryStart(const out array<XComGameStateNetworkManager.PendingGameData> Queue)
{
	local int i;

	for (i = Queue.Length - 1; i >= 0 && Queue[i].GameDataType == eGDT_History; i--)
	{
		if (Queue[i].BunchOffset == 0)
		{
			return i;
		}
	}
	return -1;
}

// Guest (CoopLink.GuestJoined): a new connection to the host. No turn frames of this game wait for its ack there, and no
// whole history of the host is on its way yet.
static function HostConnected()
{
	default.bFramesUnacked = false;
	default.bWholeDue = false;
}

// Guest, the mission ended on its turn: the sender's slot and the loss type of the end (X2TacticalGameRuleset.EndBattle
// sets it on the machine that ends the battle), ahead of the frames.
static function array<byte> MissionEndParams(UICombatLoseType LoseType, bool bPromptForRestart)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(LoseType, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bPromptForRestart ? 1 : 0, Params);
	return Params;
}

// CoopLink.Tick, host: forward the frames a guest sent to every guest.
// As a full history, not a partial one: a partial history carries the size and hash of the history it builds
// on ("base"), and once the host has applied guest 1's partial history its base is guest 1's newest frame,
// which guest 2 does not have yet. Relayed partial histories therefore always failed on guest 2 ("Base size
// mismatch ... Base hash mismatch", OnSendError_RequestNewHistory) and the engine sent the full history
// after that error round trip anyway (runs mission3-20261112-192009, -194635). Two-player games never hit it.
static function SendRelay()
{
	default.bRelayPending = false;
	Announce("relay");
	`log("relayed the history (" $ `XCOMHISTORY.GetNumGameStates() @ "frames) to" @ default.RelayAckSlots.Length @ "guests",, 'CoopHandoff');
}

// CoopLink.Tick, host: the whole history in place of its handoff's partial one, which a closing connection took down
// (TransferDropped). A watching guest acknowledges a whole history like the partial one it replaces
// (OnReceiveHistory), so the handoff counts the acks of the guests still connected again; the ruleset subtracts a
// guest whose roll call is still running when that call ends (OnGuestDisconnected).
// An ack of the dropped partial history still on its way when this runs counts as one of these.
static function ResendHandoff()
{
	local CoopTacticalRuleset Rules;

	default.bHandoffResendPending = false;
	Rules = class'CoopSession'.static.InTactical() ? CoopTacticalRuleset(`TACTICALRULES) : none;
	if (Rules == none || !Rules.IsInState('TurnPhase_CoopHandoff') || Rules.AcksNeeded <= 0
		|| class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		return;
	}
	Rules.AcksNeeded = class'CoopRole'.default.ConnectedSlots.Length;
	Announce("handoff");
	`log("handoff: sent the whole history (" $ `XCOMHISTORY.GetNumGameStates() @ "frames) in place of the dropped partial one,"
		@ "waiting for" @ Rules.AcksNeeded @ "acks",, 'CoopHandoff');
}

// Host, back on the Avenger after a mission: send the campaign; the guests enter it on "CoopEnterAvenger".
static function HostSendCampaign()
{
	if (HoldSend("campaign"))
	{
		return;
	}
	if (default.MissionAckSlots.Length > 0)
	{
		`log("a pending mission ack is dropped: the campaign replaces it",, 'CoopHandoff');
		default.MissionAckSlots.Length = 0;
	}
	default.CampaignAckSlots = ExpectedAckSlots();
	class'CoopResync'.static.Sending();
	SendWhole("campaign");
	`log("campaign history sent to guests, waiting for ack",, 'CoopHandoff');
}

// Host: a whole history for the guests; CoopHistoryPacer hands a large one to the connection in batches.
// Option (CoopLink.bPartialResend): once a whole history went out this session, send the next ones as the engine's
// partial history, a binary delta against the last history data both ends hold
// (XComGameStateNetworkManager.BaseHistoryData), announced with "CoopNextIsWhole" so the guest treats it as the
// whole history. A guest's history survives its trip through the main menu.
static function SendWhole(string Kind)
{
	Announce(Kind);
}

// Host: a whole history goes out once the partners heard that this game blocks for it (PHASE_SENDING), ANNOUNCE_LEAD
// later. A send blocks the game while it is written: 13 s for 62 MB in the lab. With no partners it goes at once.
static function Announce(string Kind)
{
	if (default.AnnouncedKinds.Length == 0 && !class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_SENDING))
	{
		WriteHistory(Kind);
		class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_SENDING);    // Begin set it with no partner to tell
		return;
	}
	if (default.AnnouncedKinds.Length == 0)
	{
		default.AnnouncedAt = class'CoopLink'.static.Now();
	}
	if (default.AnnouncedKinds.Find(Kind) == INDEX_NONE)
	{
		default.AnnouncedKinds.AddItem(Kind);
	}
	class'CoopLinkTimer'.static.Ensure();
}

// Host, from CoopLink.Tick: the announced sends go out once the beat had time to leave. bNow: they go out now, for a
// block that starts before the next tick (CoopSharedMovie: a story movie blocks the game, and the sends would wait
// behind it).
static function SendAnnounced(optional bool bNow)
{
	local float Waited;
	local array<string> Kinds;
	local string Kind;

	if (default.AnnouncedKinds.Length == 0)
	{
		return;
	}
	Waited = class'CoopLink'.static.Now() - default.AnnouncedAt;
	if (!bNow && Waited >= 0 && Waited < class'CoopHeartbeat'.const.ANNOUNCE_LEAD)
	{
		return;
	}
	Kinds = default.AnnouncedKinds;
	default.AnnouncedKinds.Length = 0;
	foreach Kinds(Kind)
	{
		if ((Kind == "campaign" || Kind == "mission") && HoldSend(Kind))
		{
			continue;    // held again until every connection is an approved guest
		}
		WriteHistory(Kind);
	}
	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_SENDING);
}

// Seconds since a whole history went out on this map; 999 when none did. A command sent in the same moment can miss the
// guest, which starts to apply the history (a story movie's start: CoopSharedMovie.TickHold).
static function float WroteAgo()
{
	local float Ago;

	if (!default.bWrote)
	{
		return 999.0;
	}
	Ago = class'CoopLink'.static.Now() - default.WroteAt;
	if (Ago < 0.0)
	{
		return 999.0;
	}
	return Ago;
}

// Host: the whole history goes out now; the game blocks while the engine writes it
static function WriteHistory(string Kind)
{
	default.bWrote = true;
	default.WroteAt = class'CoopLink'.static.Now();
	`log("host: the" @ Kind @ "history goes out now",, 'CoopTacticalNet');
	Send("CoopWholeNext");    // the guests' turn frames go as whole histories until this one is in (WholeInstead)
	if (Kind == "relay" || Kind == "handoff" || Kind == "shared")
	{
		`XCOMNETMANAGER.SendHistory(`XCOMHISTORY, `XEVENTMGR);
		class'CoopHistoryPacer'.static.TakeOver();
		if (Kind == "shared")
		{
			class'CoopSharedTurn'.default.SentFrames = `XCOMHISTORY.GetNumGameStates();    // the whole history holds every frame so far
		}
		return;
	}
	class'CoopSession'.static.SweepInPlace(true);
	if (class'CoopLink'.default.bPartialResend && class'CoopLink'.default.WholeSendCount > 0)
	{
		RestoreBase("host");
		Send("CoopNextIsWhole");
		`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
		class'CoopHistoryPacer'.static.TakeOver();
		`log(Kind @ "history sent as a partial history (delta), frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopHandoff');
		return;
	}
	`XCOMNETMANAGER.SendHistory(`XCOMHISTORY, `XEVENTMGR);
	class'CoopHistoryPacer'.static.TakeOver();
	class'CoopLink'.default.WholeSendCount++;
}

// Host: every history reaches every connection, so a campaign or mission history waits while a connection is not a
// guest whose mods matched (CoopJoin.AllConnectionsApproved): a join whose check runs would get it before its answer,
// a refused guest before it drops its connection. The newest request is the one sent later, as a mission send
// replaces a campaign send and the other way round.
static function bool HoldSend(string Kind)
{
	if (class'CoopJoin'.static.AllConnectionsApproved())
	{
		default.HeldSend = "";
		return false;
	}
	if (default.HeldSend != Kind)
	{
		`log("host:" @ Kind @ "history held: a join's mod check runs or a refused guest is still connected (connections="
			$ `XCOMNETMANAGER.Connections.Length @ "guests=" $ class'CoopLink'.static.SlotList(class'CoopRole'.default.ConnectedSlots) $ ")",, 'CoopHandoff');
	}
	default.HeldSend = Kind;
	class'CoopLinkTimer'.static.Ensure();
	return true;
}

// Host (CoopHistoryPacer.ConnectionClosed): a paced history send was dropped because a connection closed. A campaign or
// mission history that guests have not acknowledged goes out again on the held-send path: once every connection is an
// approved guest, and to nobody when no connection is left.
// 3-4 players: a relay that guests have not acknowledged goes out again to the guests still connected. They threw away
// its pieces ("CoopHistoryDropped"), so without it their acks never come: a switch held for them stays held, and the
// list takes the acks of the host's next handoff, which then waits for good.
// 3-4 players: so does the host's own handoff, which waits for those guests' acks (ResendHandoff).
// Shared turns: so does a send of the shared turn (the host's streamed frames, the aliens' frames, the frames at the
// turn's start) that guests have not acknowledged: the guests still connected get the whole history, which a watching
// guest acknowledges like the partial one (OnReceiveHistory). Without it the host waits in PHASE_SYNC, or streams no
// more, until some other whole send comes.
static function TransferDropped()
{
	local CoopTacticalRuleset Rules;
	local string Kind;

	Rules = class'CoopSession'.static.InTactical() ? CoopTacticalRuleset(`TACTICALRULES) : none;
	if (Rules != none && Rules.IsInState('TurnPhase_CoopHandoff') && Rules.AcksNeeded > 0
		&& class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		default.bHandoffResendPending = true;
		`log("host: the handoff's history transfer was dropped: the whole history goes out to the guests still connected",, 'CoopHandoff');
		class'CoopLinkTimer'.static.Ensure();
	}
	if (default.RelayAckSlots.Length > 0 && class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		default.RelayAckSlots = class'CoopRole'.default.ConnectedSlots;
		default.bRelayPending = true;
		`log("host: the relay transfer was dropped: it goes out again to the guests still connected",, 'CoopHandoff');
		class'CoopLinkTimer'.static.Ensure();
	}
	if (class'CoopLink'.default.bMissionRunning && class'CoopSharedTurn'.default.SyncAckSlots.Length > 0
		&& class'CoopRole'.default.ConnectedSlots.Length > 0)
	{
		class'CoopSharedTurn'.default.SyncAckSlots = class'CoopRole'.default.ConnectedSlots;
		Announce("shared");
		`log("host: the shared turn's send was dropped with a closing connection: the whole history goes out to players"
			@ class'CoopLink'.static.SlotList(class'CoopRole'.default.ConnectedSlots),, 'CoopHandoff');
	}
	if (default.MissionAckSlots.Length > 0)
	{
		Kind = "mission";
	}
	else if (default.CampaignAckSlots.Length > 0)
	{
		Kind = "campaign";
	}
	if (Kind == "" || default.HeldSend != "")
	{
		return;
	}
	default.HeldSend = Kind;
	`log("host: the" @ Kind @ "history transfer was dropped: it goes out again to the guests still connected",, 'CoopHandoff');
	class'CoopLinkTimer'.static.Ensure();
}

// Guest ("CoopHistoryDropped"): the host stopped the history it was sending and sends it again. The pieces of it that
// arrived wait in InGameData for the rest, which never comes; the new send's pieces would queue behind them.
static function DropPartialHistory()
{
	local XComGameStateNetworkManager NetMgr;
	local int i, Removed;

	NetMgr = `XCOMNETMANAGER;
	for (i = NetMgr.InGameData.Length - 1; i >= 0; i--)
	{
		if (NetMgr.InGameData[i].GameDataType == eGDT_History || NetMgr.InGameData[i].GameDataType == eGDT_HistoryDelta)
		{
			NetMgr.InGameData.Remove(i, 1);
			Removed++;
		}
	}
	`log("guest: the host dropped the history it was sending: removed" @ Removed @ "pieces of it; it comes again",, 'CoopHandoff');
}

// CoopLink.Tick, host: the held history goes out once every connection is a guest whose mods matched. A coalesced
// join send still due (CoopLink.bJoinSendPending) sends it for every join instead.
static function SendHeld()
{
	local string Kind;

	if (default.HeldSend == "" || class'CoopLink'.default.bJoinSendPending || !class'CoopJoin'.static.AllConnectionsApproved())
	{
		return;
	}
	Kind = default.HeldSend;
	default.HeldSend = "";
	if (`XCOMNETMANAGER.Connections.Length == 0)
	{
		`log("host: the held" @ Kind @ "history is dropped: no guest is connected",, 'CoopHandoff');
		return;
	}
	`log("host: every connection is a guest whose mods matched: sending the held" @ Kind @ "history",, 'CoopHandoff');
	if (Kind == "mission")
	{
		HostSendMission();
	}
	else
	{
		HostSendCampaign();
	}
}

// The partial history is a delta against BaseHistoryData, the last history data both ends hold. A guest that left
// the Avenger after a connection timeout came back with it empty ("Base size mismatch: 378172 != 0", soakpartial
// 2026-11-18; the engine then sent the whole history). Keep a copy while connected (CoopLink.Tick, every 5 s and on
// any size change) and put it back when it has gone empty before a delta that stands in for a whole history.
static function KeepBase()
{
	local XComGameStateNetworkManager NetMgr;
	local float Now;

	if (!class'CoopLink'.default.bPartialResend)
	{
		return;
	}
	NetMgr = `XCOMNETMANAGER;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (NetMgr.BaseHistoryData.Length > 0 && (NetMgr.BaseHistoryData.Length != default.SavedBase.Length || Abs(Now - default.SavedBaseAt) >= 5.0f))
	{
		default.SavedBase = NetMgr.BaseHistoryData;
		default.SavedBaseAt = Now;
	}
}

static function RestoreBase(string Who)
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = `XCOMNETMANAGER;
	if (NetMgr.BaseHistoryData.Length == 0 && default.SavedBase.Length > 0)
	{
		NetMgr.BaseHistoryData = default.SavedBase;
		`log(Who $ ": history base was empty; restored the kept copy (" $ default.SavedBase.Length @ "bytes)",, 'CoopHandoff');
	}
}

// Host: the mission has started here; bring the guests in.
// A campaign send still waiting for its ack is dropped: both are acknowledged with "CoopMissionHistoryAck", and a
// stale campaign wait took the guest's ack of the mission and told it to enter the Avenger with the mission's
// history; the guest crashed building unit visuals there (chosenassault 2026-11-16: the guest rejoined on the
// Avenger, the delayed campaign send went out, and 0.1 s later the host closed the connection to build the mission).
// A guest that holds the mission's history already (CoopDropWait.HasMission) acknowledges a whole history with
// "CoopHistoryAck" once it is on the map, never with "CoopMissionHistoryAck": a send for a guest joining the running
// mission waits only for the guests that have yet to load the map.
static function HostSendMission()
{
	local int Slot;

	if (HoldSend("mission"))
	{
		return;
	}
	if (default.CampaignAckSlots.Length > 0)
	{
		`log("a pending campaign ack is dropped: the mission replaces it",, 'CoopHandoff');
		default.CampaignAckSlots.Length = 0;
	}
	default.MissionAckSlots = ExpectedAckSlots();
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (class'CoopDropWait'.static.HasMission(Slot))
		{
			default.MissionAckSlots.RemoveItem(Slot);
		}
	}
	SendWhole("mission");
	`log("mission history sent to guests, waiting for the acks of" @ class'CoopLink'.static.SlotList(default.MissionAckSlots),, 'CoopHandoff');
}

static function array<int> ExpectedAckSlots()
{
	local array<int> Slots;

	Slots = class'CoopRole'.default.ConnectedSlots;
	if (Slots.Length == 0)
	{
		Slots.AddItem(-1);    // a guest whose slot is not known yet
	}
	return Slots;
}

// Host: one guest acknowledged; true when the last missing ack came in.
static function bool TakeAck(out array<int> Pending, int Slot)
{
	local int Idx;

	if (Pending.Length == 0)
	{
		return false;
	}
	Idx = Pending.Find(Slot);
	if (Idx == INDEX_NONE)
	{
		Idx = Pending.Find(-1);
	}
	if (Idx == INDEX_NONE)
	{
		`log("an ack from player" @ Slot @ "was not awaited (missing:" @ class'CoopLink'.static.SlotList(Pending) $ "): ignored",, 'CoopHandoff');
		return false;
	}
	Pending.Remove(Idx, 1);
	return Pending.Length == 0;
}

// CoopRole, host: a guest is gone; stop waiting for its acknowledgements.
static function OnGuestGone(int Slot)
{
	if (default.CampaignAckSlots.Find(Slot) != INDEX_NONE && TakeAck(default.CampaignAckSlots, Slot))
	{
		Send("CoopEnterAvenger");
		`log("the last guest without the campaign left: telling the others to enter the Avenger",, 'CoopHandoff');
	}
	if (default.MissionAckSlots.Find(Slot) != INDEX_NONE && TakeAck(default.MissionAckSlots, Slot))
	{
		Send("CoopLoadMission");
		`log("the last guest without the mission history left: telling the others to load the map",, 'CoopHandoff');
	}
	if (default.RelayAckSlots.Find(Slot) != INDEX_NONE && TakeAck(default.RelayAckSlots, Slot))
	{
		ForwardPendingSwitch("the last guest without the relayed frames left");
	}
}

function OnReceiveHistory(XComGameStateHistory InHistory, X2EventManager EventManager)
{
	local XComGameStateVisualizationMgr VisMgr;

	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_APPLYING);
	default.bWholeDue = false;
	if (class'CoopJoin'.static.RefusedHere())
	{
		`log("history ignored: this join's mods differ from the host's",, 'CoopHandoff');
		return;
	}

	class'CoopLink'.default.bHistorySinceJoin = true;    // the join watchdog in CoopLink.Tick

	// Outside a mission the received history is either the campaign (in the shell, a map change follows)
	// or the host's running mission, which this copy loads next. The current map's visualization manager
	// would build visuals for the mission's frames on the Avenger, where there is no tactical presentation:
	// unit visualizers failed with "Accessed None 'PRES'" in every run and once crashed the guest
	// ("GettingNameData", run mission-20261112-114553). A new map brings a new manager, enabled by its bootstrap.
	VisMgr = XComGameReplicationInfo(class'WorldInfo'.static.GetWorldInfo().GRI) != none ? XComGameReplicationInfo(class'WorldInfo'.static.GetWorldInfo().GRI).VisualizationMgr : none;
	if (class'CoopRole'.static.IsGuest() && !class'CoopSession'.static.InTactical() && VisMgr != none)
	{
		VisMgr.EnableBuildVisualization(false);
		`log("history received outside a mission: visualization of its frames turned off on this map",, 'CoopHandoff');
	}
	if (class'CoopRole'.static.IsGuest() && class'CoopSession'.static.InTactical())
	{
		// During a mission a full history is the engine's own resend: a guest that could not apply a partial
		// history asks for it ("OnSendError_RequestNewHistory") and the host's network manager sends the whole
		// history instead (seen for the second guest of a relay, run mission3-20261112-192009). Acknowledge it
		// as the partial history it replaces.
		`log("full history received during the mission (resent instead of a partial one) frames=" $ InHistory.GetNumGameStates()
			@ "shown=" $ CoopTacticalRuleset(`TACTICALRULES).ShownFrame() @ "current=" $ InHistory.GetCurrentHistoryIndex(),, 'CoopHandoff');
		SendHistoryAck();
		StreamCinematicMaps();
		// after the units are read: the rebuild sets the history's current index back to the frame on screen
		CoopTacticalRuleset(`TACTICALRULES).OnHistoryRead("the full history");
		return;
	}
	if (!class'CoopRole'.static.IsGuest())
	{
		// The host receives a whole history only in place of a guest's partial history: the guest sent its turn frames
		// this way while the host sent a whole history (WholeInstead), or the host could not apply the guest's partial
		// history (a hand-over to a third player ran while the host sent that player the join history, so the base of
		// the partial history was stale: "Base hash mismatch", run relay_rejoin-20261204-234831) and asked for the whole
		// one (AnswerHistoryRequest). It carries the same frames, so the same follow-up is due: the ack the sender's
		// handoff waits for, the frames' effects and the relay to the other guests, whose switch waits for it. Without
		// it nobody got the turn.
		`log("full history received from a guest (resent instead of a partial one) frames=" $ InHistory.GetNumGameStates(),, 'CoopHandoff');
		OnReceivePartialHistory(InHistory, EventManager);
		return;
	}
	SendMissionHistoryAck();
}

// Guest: the full history arrived; the ack names this guest's slot.
static function SendMissionHistoryAck()
{
	local array<byte> Params;

	// during a mission launch: if "CoopLoadMission" does not follow, CoopLink.Tick loads the mission itself
	if (class'CoopMissionLoading'.default.bActive && !class'CoopMissionLoading'.default.bReturn && !class'CoopMissionLoading'.default.bJoin)
	{
		class'CoopMissionLoading'.default.AckedAt = class'CoopMissionLoading'.static.ClockSeconds();
	}

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionHistoryAck", Params);
}

// Any machine: a partial history (or the full one resent in its place) arrived. The ack names the sender's
// slot, so the host can tell whose ack for its relay is still missing.
static function SendHistoryAck()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.LocalSlot(), Params);
	class'CoopLedger'.static.Send("CoopHistoryAck", Params);
}

// CoopLink.Tick: a partial history's ack, or a history mark's answer, held by a test hook goes out once due.
static function SendHeldAck()
{
	if (default.HeldAckDueAt != 0 && class'CoopDropWait'.static.Since(default.HeldAckDueAt) >= 0)
	{
		default.HeldAckDueAt = 0;
		`log("test: the held partial history ack goes out",, 'CoopHandoff');
		SendHistoryAck();
	}
	if (default.HeldMarkDueAt != 0 && class'CoopDropWait'.static.Since(default.HeldMarkDueAt) >= 0)
	{
		default.HeldMarkDueAt = 0;
		`log("test: the held answer to history mark" @ default.HeldMark @ "goes out",, 'CoopHandoff');
		SendMarkAnswer(default.HeldMark);
	}
}

// The answer to the history mark Mark (CoopHistoryPacer); a guest's names the slot the host gave it.
static function SendMarkAnswer(int Mark)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Mark, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.static.IsGuest()
		? class'CoopRole'.default.AssignedSlot : class'XComGameState_CoopCampaign'.const.SLOT_HOST, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopHistoryMarkAck", Params);
}

// Host: every guest has the relayed frames; pass on the guest-to-guest switch that waited for them.
static function ForwardPendingSwitch(string Why)
{
	local int Slot;

	if (default.PendingSwitchSlot < 0)
	{
		return;
	}
	Slot = default.PendingSwitchSlot;
	default.PendingSwitchSlot = -1;
	ForwardSwitch(Slot, default.PendingSwitchInitiative, default.PendingSwitchIndex, default.PendingSwitchFlags, Why);
}

// Host: a guest's "CoopSwitchTurn" for another guest goes on to that guest. The host watches that guest's turn from
// here on, so it handles that guest's drop during it (CoopTacticalRuleset.OnGuestDisconnected). A guest who is away
// gets the turn once it is back (CoopDropWait; the ruleset sends the switch again); the host takes the turn over at
// once from a guest who does not play: nobody else would play it.
static function ForwardSwitch(int Slot, int InitiativeID, int Index, int Flags, string Why)
{
	local CoopTacticalRuleset Rules;

	Rules = CoopTacticalRuleset(`TACTICALRULES);
	if (Rules != none)
	{
		Rules.WatchingSlot = Slot;
		Rules.HandedInitiativeID = InitiativeID;
		Rules.HandoverIndex = Index;
		Rules.HandoverFlags = Flags;
		if (class'CoopDropWait'.static.IsAwaited(Slot))
		{
			`log(Why $ ": player" @ Slot @ "is away: its turn waits for it (initiative" @ InitiativeID $ ")",, 'CoopHandoff');
			return;
		}
		if (!class'CoopDropWait'.static.GuestPlays(Slot))
		{
			Rules.TakeTurnBack(Why $ ": player" @ Slot @ "has left");
			return;
		}
	}
	class'CoopTacticalKismet'.static.Send();    // the kismet state the host applied from the guest that handed over
	SendSwitchTurn(Slot, InitiativeID, Index, Flags);
	`log(Why $ ": forwarded switch to player" @ Slot,, 'CoopHandoff');
}

// Host (CoopLink): the connection closes for a mission's build or its return. No guest answers a relay of the old
// mission's frames any more, and a list left waiting would take the guests' acks of the next mission's first handoff.
static function ForgetRelay()
{
	local string Kind, Kinds;

	if (default.AnnouncedKinds.Length > 0)
	{
		foreach default.AnnouncedKinds(Kind)
		{
			Kinds @= Kind;
		}
		`log("host: the announced" $ Kinds @ "history send is dropped: the connection closes",, 'CoopHandoff');
		default.AnnouncedKinds.Length = 0;
		class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_SENDING);
	}
	if (default.RelayAckSlots.Length > 0 || default.bRelayPending || default.PendingSwitchSlot >= 0)
	{
		`log("host: relay dropped with the connection: acks missing" @ class'CoopLink'.static.SlotList(default.RelayAckSlots)
			@ "pending=" $ class'CoopHarness'.static.BoolStr(default.bRelayPending) @ "held switch to player" @ default.PendingSwitchSlot,, 'CoopHandoff');
	}
	default.RelayAckSlots.Length = 0;
	default.bRelayPending = false;
	default.bRelayDeferred = false;
	default.PendingSwitchSlot = -1;
}

function OnReceivePartialHistory(XComGameStateHistory InHistory, X2EventManager EventManager)
{
	local CoopTacticalRuleset Rules;

	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_APPLYING);
	if (class'CoopJoin'.static.RefusedHere())
	{
		`log("partial history ignored: this join's mods differ from the host's",, 'CoopHandoff');
		return;
	}
	if (class'CoopRole'.static.IsGuest() && default.bPartialIsWhole)
	{
		default.bPartialIsWhole = false;
		`log("partial history received in place of a whole one, frames=" $ InHistory.GetNumGameStates(),, 'CoopHandoff');
		OnReceiveHistory(InHistory, EventManager);
		return;
	}
	Rules = CoopTacticalRuleset(`TACTICALRULES);
	`log("partial history received frames=" $ InHistory.GetNumGameStates() @ "shown=" $ ((Rules != none) ? Rules.ShownFrame() : -1)
		@ "current=" $ InHistory.GetCurrentHistoryIndex(),, 'CoopHandoff');
	if (!class'CoopRole'.static.IsGuest())
	{
		class'CoopLedger'.static.HistoryApplied();
	}
	if (default.TestAckHoldSeconds > 0)
	{
		if (!class'CoopQuietLink'.static.AckLostWithLink())
		{
			default.HeldAckDueAt = Max(1, class'CoopMissionLoading'.static.ClockSeconds() + default.TestAckHoldSeconds);
			`log("test: holding the partial history ack" @ default.TestAckHoldSeconds @ "s (TestAckHoldSeconds)",, 'CoopHandoff');
		}
		default.TestAckHoldSeconds = 0;
	}
	else
	{
		SendHistoryAck();
	}
	class'CoopListenerRepair'.static.RepairAll("partial history");
	if (class'CoopSession'.static.InTactical())
	{
		StreamCinematicMaps();
	}
	// after the listener repair and the cinematic maps, which read the units of the frames that just arrived: the
	// rebuild sets the history's current index back to the frame on screen
	if (Rules != none)
	{
		Rules.OnHistoryRead("a partial history");
	}
	if (Rules != none && !class'CoopRole'.static.IsGuest())
	{
		Rules.OnPartialHistory();
	}
	// 3-4 players: guests connect only to the host, so the host forwards a guest's frames to every guest
	// (the sender gets them back too and simply acknowledges)
	// Sent on the next tick, not from inside this receive callback: sent from here, only the guest that sent
	// the frames got them back and the other guest never did (run mission3-20261112-185409).
	// Frames that end the mission are not forwarded: the host runs the end and closes the connection for the return.
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1 && (Rules == none || !Rules.bRemoteEnded))
	{
		RelayGuestFrames();
	}
}

// Host: forward the frames a guest sent. A relay is a whole history sent to every connection, the sender's too, and a
// machine re-reads a history it receives; the guest that holds the shared-turn token is still acting and must not get
// one, and a second relay would overwrite the acknowledgements of the first. The relay waits for the token's return
// or the holder's drop (ReleaseRelay): one relay per lease.
static function RelayGuestFrames()
{
	if (class'CoopSharedTurn'.static.GuestActs())
	{
		default.bRelayDeferred = true;
		return;
	}
	QueueRelay();
}

static function QueueRelay()
{
	default.RelayAckSlots = class'CoopRole'.default.ConnectedSlots;
	default.bRelayPending = true;
	class'CoopLinkTimer'.static.Ensure();
}

// Host: the guest holder returned the token or dropped. The relay that waited goes out when a guest is left to get it.
static function ReleaseRelay()
{
	if (default.bRelayDeferred)
	{
		default.bRelayDeferred = false;
		if (class'CoopRole'.default.ConnectedSlots.Length > 0)
		{
			QueueRelay();
		}
	}
}

// Host: a relay is queued or its acknowledgements are missing.
static function bool RelayInFlight()
{
	return default.RelayAckSlots.Length > 0 || default.bRelayPending;
}

// A unit's cinematic maps (its template's strMatineePackages: its reveal and ability matinees) stream on the machine
// that creates the unit (XComGameState_Unit.PostCreateInit), and for the units already there on a machine that loads
// the mission (X2TacticalGameRuleset.AddCharacterStreamingCinematicMaps). A unit the other machine created arrives in
// its frames, where neither runs; without its maps its reveal finds no matinee and shows none (run
// 20261129-220335-test_reveal_guest: the host played CIN_Archon_Reveal_3_CamF, the guest held no CIN_Archon level and
// played no reveal). Stream the maps of the history's units as a mission load does, blocking: the replay shows the
// received frames right after this.
static function StreamCinematicMaps()
{
	local X2CharacterTemplateManager Templates;
	local X2CharacterTemplate Template;
	local XComGameState_Unit Unit;
	local LevelStreaming Level;
	local array<string> Maps;
	local string Map, Added;
	local bool bStreamed;

	Templates = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Template = Templates.FindCharacterTemplate(Unit.GetMyTemplateName());
		if (Template == none)
		{
			continue;
		}
		foreach Template.strMatineePackages(Map)
		{
			if (Map != "" && Maps.Find(Map) == INDEX_NONE)
			{
				Maps.AddItem(Map);
			}
		}
	}
	foreach Maps(Map)
	{
		bStreamed = false;
		foreach class'WorldInfo'.static.GetWorldInfo().StreamingLevels(Level)
		{
			if (Level.PackageName == name(Map))
			{
				bStreamed = true;
				break;
			}
		}
		if (!bStreamed)
		{
			`MAPS.AddStreamingMap(Map, , , true).bForceNoDupe = true;
			Added @= Map;
		}
	}
	if (Added != "")
	{
		`log("cinematic maps streamed for units the other machine created:" $ Added,, 'CoopHandoff');
	}
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local CoopTacticalRuleset Rules;
	local int Slot, InitiativeID, Index, Flags, Mark, i;
	local string Mission, TurnMode;

	if (Command == "CoopHistoryMark")
	{
		// every piece sent before the mark is in (CoopHistoryPacer); a guest answers with the slot the host gave it
		Mark = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (RawParams.Length >= 8)
		{
			i = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
			Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
			class'CoopStatusLine'.static.NoteProgress(i, Index);
			// the last batch of a large transfer: the engine applies the history once its last piece is in, and its
			// game blocks meanwhile (24 s for 62 MB in run 20261129-201009-test_lategame_size[64]). This mark is
			// handled before the apply: its answer reached the host before the apply's end in that run.
			if (i >= Index && Index >= class'CoopHeartbeat'.default.ApplyAnnouncePieces)
			{
				class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_APPLYING);
			}
		}
		if (default.TestMarkHoldSeconds > 0)
		{
			default.HeldMark = Mark;
			default.HeldMarkDueAt = Max(1, class'CoopMissionLoading'.static.ClockSeconds() + default.TestMarkHoldSeconds);
			`log("test: the answer to history mark" @ Mark @ "waits" @ default.TestMarkHoldSeconds @ "s (TestMarkHoldSeconds)",, 'CoopHandoff');
			default.TestMarkHoldSeconds = 0;
			return;
		}
		SendMarkAnswer(Mark);
		return;
	}
	if (Command == "CoopHistoryMarkAck")
	{
		Mark = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		class'CoopHistoryPacer'.static.OnMarkAck(Mark, Slot);
		if (class'CoopRole'.static.IsGuest())
		{
			class'CoopQuietLink'.static.MarkAnswered();
		}
		return;
	}
	if (Command == "CoopHistoryDropped")
	{
		if (class'CoopRole'.static.IsGuest())
		{
			default.bWholeDue = false;    // the host sends it again, after "CoopWholeNext"
			DropPartialHistory();
		}
		return;
	}
	if (Command == "CoopWholeNext")
	{
		if (class'CoopRole'.static.IsGuest())
		{
			default.bWholeDue = true;
		}
		return;
	}
	if (Command == "OnSendError_RequestNewHistory")
	{
		if (class'CoopRole'.static.IsGuest())
		{
			AnswerHistoryRequest();
		}
		else
		{
			class'CoopHistoryPacer'.static.TakeOver();    // the engine queued the host's whole history for every guest
		}
		return;
	}
	if (Command == "CoopMissionHistoryAck" && !class'CoopRole'.static.IsGuest())
	{
		Slot = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : -1;
	}
	if (Command == "CoopMissionHistoryAck" && default.CampaignAckSlots.Length > 0 && !class'CoopRole'.static.IsGuest()
		&& !class'CoopSession'.static.InTactical())
	{
		// the guests acknowledge every full history; after a mission it is the campaign
		if (TakeAck(default.CampaignAckSlots, Slot))
		{
			for (i = 0; i < class'CoopRole'.default.ConnectedSlots.Length; i++)
			{
				class'CoopRoster'.static.MarkLoading(class'CoopRole'.default.ConnectedSlots[i]);    // merges wait (CoopSession.FlushBatch)
			}
			Send("CoopEnterAvenger");
			`log("guests have the campaign: telling them to enter the Avenger",, 'CoopHandoff');
		}
		return;
	}
	if (Command == "CoopNextIsWhole")
	{
		if (class'CoopRole'.static.IsGuest())
		{
			default.bPartialIsWhole = true;
			RestoreBase("guest");
		}
		return;
	}
	if (Command == "CoopEnterAvenger")
	{
		if (class'CoopRole'.static.IsGuest() && !class'CoopSession'.static.InTactical())
		{
			EnterAvengerAsGuest();
		}
		return;
	}
	if (Command == "CoopMissionHistoryAck")
	{
		if (class'CoopRole'.static.IsGuest())
		{
			return;
		}
		// A guest outside the mission (one that rejoined and has not loaded the map yet) acknowledges every whole
		// history this way, a relay too. Acks come in the order of the sends: the mission send that awaits this guest
		// takes its ack first, a relay the next one.
		if (default.MissionAckSlots.Find(Slot) == INDEX_NONE && default.RelayAckSlots.Find(Slot) != INDEX_NONE)
		{
			if (TakeAck(default.RelayAckSlots, Slot))
			{
				ForwardPendingSwitch("relay acknowledged");
			}
			return;
		}
		if (default.MissionAckSlots.Find(Slot) != INDEX_NONE || default.MissionAckSlots.Find(-1) != INDEX_NONE)
		{
			// the guest holds the mission's history: a later send for a guest joining the mission does not wait for it
			class'CoopDropWait'.static.NoteMissionAck(Slot);
		}
		if (TakeAck(default.MissionAckSlots, Slot))
		{
			Send("CoopLoadMission");
			`log("guest has the mission history: telling it to load the map",, 'CoopHandoff');
		}
		return;
	}
	if (Command == "CoopLoadMission")
	{
		// a guest already in the mission ignores it (the host resent the history for a guest joining late)
		if (class'CoopRole'.static.IsGuest() && !class'CoopSession'.static.InTactical())
		{
			LoadMissionAsWatcher();
		}
		return;
	}
	if (Command == "CoopMissionReturning")
	{
		`log("the host is going back to the Avenger; the connection closes until it is there",, 'CoopHandoff');
		class'CoopMissionReport'.static.Receive(RawParams);
		class'CoopMissionLoading'.static.Begin("", true);
		class'CoopMissionSummaryView'.static.Open();    // the leave for the trip waits for its close (CoopLink.FastTick)
		return;
	}
	if (Command == "CoopMissionBuilding")
	{
		`log("the host is building the mission; the connection closes until its first turn",, 'CoopHandoff');
		// the mission's name and its turn mode, each empty when the host sends none, then the drop-ship briefing's
		// mission, read before the trip begins: its screen comes up with it
		Mission = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams) : "";
		TurnMode = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams) : "";
		class'CoopMissionLoading'.static.ReadBriefing(RawParams);
		class'CoopMissionLoading'.static.Begin(Mission, false, TurnMode);
		return;
	}
	if (Command == "CoopHistoryAck" && class'CoopRole'.static.IsGuest())
	{
		default.bFramesUnacked = false;    // the host applied this game's turn frames (a guest hears acks from the host only)
	}
	Rules = CoopTacticalRuleset(`TACTICALRULES);
	if (Rules == none)
	{
		return;
	}
	if (Command == "CoopHistoryAck")
	{
		// an ack for the host's relay, not for a handoff of its own, from a guest the relay still waits for
		Slot = RawParams.Length > 0 ? class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) : -1;
		if (!class'CoopRole'.static.IsGuest() && !class'CoopLedger'.static.Fresh(Slot, Command))
		{
			return;
		}
		if (!class'CoopRole'.static.IsGuest() && (default.RelayAckSlots.Find(Slot) != INDEX_NONE || default.RelayAckSlots.Find(-1) != INDEX_NONE))
		{
			if (TakeAck(default.RelayAckSlots, Slot))
			{
				ForwardPendingSwitch("relay acknowledged");
			}
			return;
		}
		Rules.OnHistoryAck(Slot);
	}
	else if (Command == "CoopKismet")
	{
		ReceiveKismet(RawParams);
	}
	else if (Command == "CoopMissionEnd")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (!class'CoopRole'.static.LiveGuest(Slot))
		{
			`log("host:" @ Command @ "of player" @ Slot @ "ignored: its connection is not live",, 'CoopHandoff');
			return;
		}
		Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Flags = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Rules.OnRemoteMissionEnd(UICombatLoseType(Index), Flags != 0);
	}
	else if (Command == "CoopTransfer")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (!class'CoopRole'.static.LiveGuest(Slot))
		{
			`log("host:" @ Command @ "of player" @ Slot @ "ignored: its connection is not live",, 'CoopHandoff');
			return;
		}
		Rules.OnRemoteTransfer(RawParams);
	}
	else if (Command == "CoopSwitchTurn")
	{
		ReceiveSwitchTurn(RawParams, Rules);
	}
}

// "CoopSwitchTurn"(sender, slot, initiative, index, flags). The host ignores the switch of a guest that is not live.
// Rules is the tactical ruleset; none only in a script test.
static function ReceiveSwitchTurn(array<byte> RawParams, CoopTacticalRuleset Rules)
{
	local int Sender, Slot, InitiativeID, Index, Flags;

	Sender = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	InitiativeID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Index = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Flags = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopRole'.static.IsGuest() && !class'CoopRole'.static.LiveGuest(Sender))
	{
		`log("host: CoopSwitchTurn of player" @ Sender @ "ignored: its connection is not live",, 'CoopHandoff');
		return;
	}
	if (!class'CoopRole'.static.IsGuest() && Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		// a guest handed over to another guest: forward the switch once every guest has the frames
		if (default.RelayAckSlots.Length > 0)
		{
			default.PendingSwitchSlot = Slot;
			default.PendingSwitchInitiative = InitiativeID;
			default.PendingSwitchIndex = Index;
			default.PendingSwitchFlags = Flags;
		}
		else
		{
			ForwardSwitch(Slot, InitiativeID, Index, Flags, "switch from a guest");
		}
		return;
	}
	Rules.OnSwitchTurn(Slot, InitiativeID, Index, Flags);
}

// "CoopKismet"(sender, total, offset, ints...). The host ignores the state of a guest that is not live.
static function ReceiveKismet(array<byte> RawParams)
{
	local int Sender;

	Sender = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopRole'.static.IsGuest() && !class'CoopRole'.static.LiveGuest(Sender))
	{
		`log("host: CoopKismet of player" @ Sender @ "ignored: its connection is not live",, 'CoopHandoff');
		return;
	}
	if (!class'CoopRole'.static.IsGuest() && !class'CoopLedger'.static.Fresh(Sender, "CoopKismet"))
	{
		return;
	}
	class'CoopTacticalKismet'.static.Receive(RawParams);
}

// Guest: open the Avenger with the campaign history just received (what the test harness's @mirror does). From a running
// Avenger (the host sent its campaign again for a player who joined, or for a resync) the world pauses first, and
// CoopDeparture calls this again once the pause is over.
static function EnterAvengerAsGuest()
{
	if (class'CoopDeparture'.static.Hold("opening the Avenger with the host's campaign (CoopTacticalNet.EnterAvengerAsGuest)",
		'EnterAvengerAsGuest'))
	{
		return;
	}
	ClearShellLiveDelegates();
	class'CoopSession'.default.bEnterAsMirror = true;
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_LOADING, "loading the Avenger");
	class'CoopRoster'.static.GuestLoading(true);
	// the way back from a mission, or a reload with the summary unread: the mission summary opens on the Avenger (CoopDebrief)
	class'CoopDebrief'.static.Arm(class'CoopMissionLoading'.default.bActive && class'CoopMissionLoading'.default.bReturn);
	class'CoopMissionLoading'.static.End((class'CoopMissionLoading'.default.bReturn || class'CoopMissionLoading'.default.bJoin)
		? "the game's loading screen takes over" : "the host sent the campaign instead");
	`log("entering the Avenger with the host's campaign",, 'CoopHandoff');
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("open Avenger_Root?game=XComGame.XComHeadQuartersGame");
}

// Guest: open the received history's mission map as a watcher; the loading screen shows a trip that fails
// (CoopMissionLoading.TripStarted). From a running Avenger (a Steam invite accepted there while the host plays a mission)
// the world pauses first, and CoopDeparture calls this again once the pause is over.
static function LoadMissionAsWatcher()
{
	local XComGameState_BattleData BattleData;
	local string MapCommand, Map;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none || BattleData.m_strMapCommand == "")
	{
		`log("load mission: no battle data in the received history",, 'CoopHandoff');
		return;
	}
	if (class'CoopDeparture'.static.Hold("loading the host's mission map (CoopTacticalNet.LoadMissionAsWatcher)",
		'LoadMissionAsWatcher'))
	{
		return;
	}
	MapCommand = BattleData.m_strMapCommand;
	if (default.bTestMissingMap)
	{
		default.bTestMissingMap = false;
		MapCommand = "open Plot_CoopMissingMap" $ Mid(MapCommand, InStr(MapCommand, "?"));
	}
	class'CoopTactical'.default.bEnterMissionWatching = true;
	// the loading screen stays up until the mission map shows (CoopTacticalRuleset)
	class'CoopMissionLoading'.static.Advance(class'CoopMissionLoading'.const.STEP_LOADING, "loading the map");
	class'CoopRoster'.static.GuestLoading(true);
	ClearShellLiveDelegates();    // a guest that started the game and joined from the main menu travels from the shell
	`log("loading the host's mission as a watcher:" @ MapCommand,, 'CoopHandoff');
	Map = Mid(MapCommand, InStr(MapCommand, " ") + 1);
	Map = InStr(Map, "?") != INDEX_NONE ? Left(Map, InStr(Map, "?")) : Map;
	class'CoopMissionLoading'.default.AckedAt = 0;    // the load command came: CheckLoadOverdue has nothing to retry
	class'CoopMissionLoading'.static.TripStarted(Map);
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand(MapCommand);
}

// Moved here from the test harness (first found there, 2026-11-12):
static function ClearShellLiveDelegates()
{
	local UIFiraxisLiveLogin LiveLogin;

	// A fresh install opens the Firaxis Live login screen in the shell. It removes its delegates from
	// the engine's live client only when it closes; travelling with it open leaves the shell World
	// referenced (X2FiraxisLiveClient.ConnectionStatusDelegates) and the map load asserts (UnGame.cpp:3107).
	// Its state versions of CloseScreen do not always reach the global one that clears the delegates,
	// so clear them here for every instance, then close the screen.
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIFiraxisLiveLogin', LiveLogin)
	{
		`log("clearing the Firaxis Live login screen's delegates before travel",, 'CoopHandoff');
		`FXSLIVE.ClearClientStateChangeDelegate(LiveLogin.OnClientStateChange);
		`FXSLIVE.ClearConnectionFailureDelegate(LiveLogin.OnConnectionFailure);
		`FXSLIVE.ClearConnectionStatusDelegate(LiveLogin.OnConnectionStatusChange);
		`FXSLIVE.ClearLogonDataDelegate(LiveLogin.OnLogonData);
		`FXSLIVE.ClearLoginStatusDelegate(LiveLogin.OnLoginStatus);
		`FXSLIVE.ClearCreateNewAccountDelegate(LiveLogin.OnNewAccountNotify);
		`FXSLIVE.ClearDOBDataDelegate(LiveLogin.OnDoBNotify);
		`FXSLIVE.ClearLegalInfoDelegate(LiveLogin.OnLegalNotify);
		`ONLINEEVENTMGR.ClearCheckReadyForGameInviteAcceptDelegate(LiveLogin.OnCheckReadyForGameInviteAccept);
		if (`SCREENSTACK.IsInStack(class'UIFiraxisLiveLogin'))
		{
			LiveLogin.CloseScreen();
		}
	}
}
