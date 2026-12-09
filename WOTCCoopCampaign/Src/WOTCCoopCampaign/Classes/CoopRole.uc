//---------------------------------------------------------------------------------------
//  FILE:    CoopRole.uc
//  PURPOSE: Which player slot this machine plays, and which guests are connected.
//           The host (no client connection) is slot 0. A guest learns its slot from the
//           host ("CoopSlotFor", CoopJoin's hello handshake); until then it counts as slot 1.
//           LocalSlotOverride (XComCoopCampaign.ini, or @asslot) forces a slot for tests.
//           Host side: ConnectedSlots lists the guests currently connected; who plays a guest's soldiers
//           is the guest or the host (ControllerOf, CoopDropWait).
//           Host side: which engine connections are players' (IsStranger, DropStrangers).
//---------------------------------------------------------------------------------------
class CoopRole extends Object config(CoopCampaign);

// A connection that has not logged in after the host's game ran this many seconds since the engine accepted it is no
// player's. A game that joins logs in within 3 s: 0.01 to 2.7 s from accept to PlayerJoined in the lab's logs. Until
// then such a connection holds merges and whole histories (CoopRoster.HoldMerges, CoopJoin.AllConnectionsApproved),
// and the engine sends it every history piece: the limit keeps that short. The seconds are host ticks (CoopLink.Tick,
// one a second), not the clock: while the host's game blocks (the 98 s movie after the first mission, a map load) the
// engine reads no login either, and a guest that connected just before it logs in after it (run
// 20261130-090513-steamprobe_button: the login came 3.7 s after the movie).
const LOGIN_SECONDS = 10;

var config int LocalSlotOverride;   // -1 = from the connection
var config int AssignedSlot;        // guest: slot the host gave us (0 = none yet); config only so the default may be written
var config array<int> ConnectedSlots;    // host: guest slots connected now
var config array<int> ConnectionSlots;   // host: guest slot per network connection index (-1 = none; unused since the roll call)
var config float RollCallSeconds;        // host: how long guests have to answer a roll call
var config float RollCallLoadSeconds;    // host: how long a roll call waits for a guest that loads a map, from its load's start
var config int RollToken;                // host: the roll call running (0 = none)
var config array<int> RollReplies;
var config array<int> ClosedSlots;      // host: slots whose own connection closed while the roll call runs (ConnectionClosed)
var config float RollUntil;              // host: wall clock (CoopMissionLoading.ClockSeconds) at which the roll call's time is up
var config bool bIgnoreRollCalls;       // guest, tests (@ignorerollcalls): no answer to roll calls and no connection attempt, as a game that hangs
var config array<int> LoginTicks;        // host: by engine connection index, host ticks since the engine accepted it
var config int LeaveCounts;              // host, tests (CoopHarness @waitguests): bit N set when guests left and N stayed, all on the Avenger

static function int LocalSlot()
{
	if (default.LocalSlotOverride >= 0)
	{
		return default.LocalSlotOverride;
	}
	if (!IsGuest())
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return (default.AssignedSlot > 0) ? default.AssignedSlot : class'XComGameState_CoopCampaign'.const.SLOT_GUEST;
}

static function bool IsGuest()
{
	return `XCOMNETMANAGER.HasClientConnection();
}

static function bool IsHost()
{
	return LocalSlot() == class'XComGameState_CoopCampaign'.const.SLOT_HOST;
}

// Co-op rules apply once the campaign has a co-op object (created when co-op is set up).
static function bool CoopActive()
{
	return class'XComGameState_CoopCampaign'.static.Get() != none;
}

// Host: the lowest guest slot that is not connected now and whose guest the host does not expect back
// (CoopRoster.ExpectedBack), 1..3; -1 when there is none.
static function int FreeGuestSlot()
{
	local int Slot;

	for (Slot = 1; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (default.ConnectedSlots.Find(Slot) == INDEX_NONE && !class'CoopRoster'.static.ExpectedBack(Slot))
		{
			return Slot;
		}
	}
	return -1;
}

// Host: the engine connection at this index has not logged in, so it is no player's. The engine accepts a connection
// from every address that sends a packet to the game port, and internet hosts do: 9 such connections in 6 lab runs
// from 2026-11-27 on, most from port 3478, STUN's (20261127-195541-test_guestrestart, 20261129-200533-
// test_lategame_soak). A joining game logs in (NMT_Login), and the engine writes the name it sent into the
// connection's entry right before it calls the PlayerJoined delegates (XCom2.exe +0xdf0d57); the entry is empty
// until then. Commands carry no connection index, so this name and the join nonce a guest sends as its sync point
// (CoopJoin, the entry's CurrentSyncPoint) are the only marks of a player's connection.
// The connection delegates see the entry of a closing connection (the engine removes it after them).
static function bool IsStranger(int ConnectionIdx)
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = `XCOMNETMANAGER;
	return !class'CoopRoster'.static.GuestSide() && ConnectionIdx >= 0 && ConnectionIdx < NetMgr.Connections.Length
		&& NetMgr.Connections[ConnectionIdx].ConnectedPlayerName == "";
}

// Host: connections the engine accepted that have not logged in yet.
static function int LoginsPending()
{
	local int i, Pending;

	for (i = 0; i < `XCOMNETMANAGER.Connections.Length; i++)
	{
		if (IsStranger(i))
		{
			Pending++;
		}
	}
	return Pending;
}

// Host (CoopJoin): the engine accepted a connection; it adds it at the end of its list.
static function ConnectionAccepted(int ConnectionIdx)
{
	default.LoginTicks.Length = `XCOMNETMANAGER.Connections.Length;
	if (ConnectionIdx >= 0 && ConnectionIdx < default.LoginTicks.Length)
	{
		default.LoginTicks[ConnectionIdx] = 0;
	}
	class'CoopLinkTimer'.static.Ensure();    // DropStrangers
}

// Host (CoopJoin): a connection closed; the engine removes its entry, and the later ones move up.
static function ConnectionGone(int ConnectionIdx)
{
	if (ConnectionIdx >= 0 && ConnectionIdx < default.LoginTicks.Length)
	{
		default.LoginTicks.Remove(ConnectionIdx, 1);
	}
}

// Host: closes the connection at Idx as the engine does: the connection delegates for its entry, then the entry
// leaves the list. When the engine closes it later (its time-out), it finds no entry and calls no delegate
// (DropStrangers). The engine's own connection stays open until then (23 s after this close in the live game of
// 2026-12-05): no script API closes one connection. The network manager's natives close all of them (Disconnect),
// ConnectionInfo.NetConnection is a native pointer, and the SDK has no NetConnection class; Steam's
// CloseP2PSessionWithUser closes the Steam session, not the engine connection that holds the guest's address.
static function CloseConnection(int Idx)
{
	local XComGameStateNetworkManager NetMgr;
	local CoopRole Role;

	NetMgr = `XCOMNETMANAGER;
	Role = new class'CoopRole';
	Role.NotifyClosed(NetMgr, Idx);
	NetMgr.Connections.Remove(Idx, 1);
}

// The network manager's connection delegates for entry Idx (a static function cannot call a delegate).
function NotifyClosed(XComGameStateNetworkManager NetMgr, int Idx)
{
	local delegate<XComGameStateNetworkManager.OnNotifyConnectionClosed> Closed;
	local array<delegate<XComGameStateNetworkManager.OnNotifyConnectionClosed> > Delegates;
	local int i;

	Delegates = NetMgr.NotifyConnectionClosedDelegates;
	for (i = 0; i < Delegates.Length; i++)
	{
		Closed = Delegates[i];
		Closed(Idx);
	}
}

// CoopLink.Tick, host: a connection that has not logged in LOGIN_SECONDS ticks after its accept leaves the network
// manager's list. The engine sends histories, merges and commands only to the connections in that list, and it calls
// the connection delegates only for them: when it closes this one (its idle time-out, InitialConnectTimeout), it finds
// no entry and calls none (XCom2.exe +0xdf0167). Its mirrors were kept at its accept (CoopMirrorKeeper).
static function DropStrangers()
{
	local XComGameStateNetworkManager NetMgr;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	for (i = Min(NetMgr.Connections.Length, default.LoginTicks.Length) - 1; i >= 0; i--)
	{
		if (!IsStranger(i))
		{
			continue;
		}
		default.LoginTicks[i]++;
		if (default.LoginTicks[i] >= LOGIN_SECONDS)
		{
			NetMgr.Connections.Remove(i, 1);
			default.LoginTicks.Remove(i, 1);
			`log("connection" @ i @ "never logged in within" @ LOGIN_SECONDS @ "s of the host's game: dropped from the network manager's list",, 'CoopRole');
		}
	}
}

// Host: a game has slot Slot. Its loads have not begun: a flag and a start left by the slot's earlier game (a game that
// quit while it loaded a map keeps them) would end the roll call's wait for this game's first load (Tick) too soon.
static function SlotConnected(int Slot, int ConnectionIdx)
{
	if (default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		default.ConnectedSlots.AddItem(Slot);
	}
	default.ClosedSlots.RemoveItem(Slot);
	if (Slot < class'CoopRoster'.default.LoadingFlags.Length)
	{
		class'CoopRoster'.default.LoadingFlags[Slot] = 0;
	}
	if (Slot < class'CoopRoster'.default.LoadingSince.Length)
	{
		class'CoopRoster'.default.LoadingSince[Slot] = 0;
	}
	class'CoopDropWait'.static.SlotJoined(Slot);
	class'CoopHeartbeat'.static.Reset(Slot);
	if (ConnectionIdx >= 0)
	{
		while (default.ConnectionSlots.Length <= ConnectionIdx)
		{
			default.ConnectionSlots.AddItem(-1);
		}
		default.ConnectionSlots[ConnectionIdx] = Slot;
	}
}

// Host: a guest slot this game still hears. A slot is not live once its connection closed, also while the roll call
// that followed the close runs (ClosedSlots): what still comes from that slot was sent by a game the host no longer
// counts. The engine gives a command no connection, so each handler checks the slot the command carries.
static function bool LiveGuest(int Slot)
{
	return Slot > 0 && default.ConnectedSlots.Find(Slot) != INDEX_NONE && default.ClosedSlots.Find(Slot) == INDEX_NONE;
}

// Host: a connection closed; Slot is the slot of the hello whose nonce the closed entry holds as its mark
// (CoopJoin.OnConnectionClosed), -1 when no hello's. Commands carry no connection, so the host asks the guests
// (RollCall). The guest of Slot cannot answer, so the roll call does not wait for its load (Tick).
static function ConnectionClosed(int ConnectionIdx, int Slot)
{
	if (RollCall())
	{
		if (Slot > 0 && default.ConnectedSlots.Find(Slot) != INDEX_NONE && default.ClosedSlots.Find(Slot) == INDEX_NONE)
		{
			default.ClosedSlots.AddItem(Slot);
			`log("a connection closed: roll call" @ default.RollToken $ "; it was player" @ Slot $ "'s, which gets no wait for a load",, 'CoopRole');
			return;
		}
		`log("a connection closed: roll call" @ default.RollToken,, 'CoopRole');
	}
}

// Host: "CoopRollCall"(token); each guest answers "CoopHere"(token, slot); a slot that did not answer within
// RollCallSeconds is gone (Tick -> RollCallDone). Callers: a closed connection, a guest's closed Steam
// session (CoopSteamJoin.HostTick), a hello that claims a slot a connected guest holds (CoopJoin.WaitForRollCall).
// False when no guest is connected.
static function bool RollCall()
{
	local array<byte> Params;

	if (default.ConnectedSlots.Length == 0)
	{
		return false;
	}
	default.RollToken = 1 + Rand(1000000);
	default.RollReplies.Length = 0;
	default.RollUntil = class'CoopMissionLoading'.static.ClockSeconds() + default.RollCallSeconds;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.RollToken, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopRollCall", Params);
	class'CoopLinkTimer'.static.Ensure();
	return true;
}

static function OnRollCall(array<byte> RawParams)
{
	local array<byte> Params;
	local int Token;

	Token = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (default.bIgnoreRollCalls)
	{
		`log("roll call" @ Token @ "ignored (@ignorerollcalls)",, 'CoopRole');
		return;
	}
	if (IsGuest() && default.AssignedSlot > 0)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Token, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.AssignedSlot, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopHere", Params);
	}
}

static function OnHere(array<byte> RawParams)
{
	local int Token, Slot;

	Token = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (IsGuest() || Token != default.RollToken || default.RollReplies.Find(Slot) != INDEX_NONE)
	{
		return;
	}
	// the roll call goes out on a connection it closed too: an answer from that slot is a game this one no longer hears
	if (default.ClosedSlots.Find(Slot) != INDEX_NONE)
	{
		`log("roll call" @ Token $ ": ignored player" @ Slot $ "'s answer: its connection closed",, 'CoopRole');
		return;
	}
	default.RollReplies.AddItem(Slot);
}

// Host: a guest that said hello during a running roll call is there (it may have reconnected after the roll
// call went out, and then never heard it).
static function MarkPresent(int Slot)
{
	if (default.RollToken != 0 && default.RollReplies.Find(Slot) == INDEX_NONE)
	{
		default.RollReplies.AddItem(Slot);
	}
}

// Host: exactly Count guests have a slot, none is still waiting for the campaign (mod check, send, ack) and none is
// loading the Avenger with it.
static function bool GuestsOnAvenger(int Count)
{
	local int Slot, Nonce;

	if (default.ConnectedSlots.Length != Count || class'CoopLink'.default.bJoinSendPending
		|| class'CoopTacticalNet'.default.HeldSend != "" || class'CoopTacticalNet'.default.CampaignAckSlots.Length > 0)
	{
		return false;
	}
	foreach class'CoopJoin'.default.ApprovalNonces(Nonce)
	{
		Slot = class'CoopJoin'.default.HelloSlots[class'CoopJoin'.default.HelloNonces.Find(Nonce)];
		if (default.ConnectedSlots.Find(Slot) != INDEX_NONE)
		{
			return false;
		}
	}
	foreach default.ConnectedSlots(Slot)
	{
		if (Slot < class'CoopRoster'.default.LoadingFlags.Length && class'CoopRoster'.default.LoadingFlags[Slot] != 0)
		{
			return false;
		}
	}
	return true;
}

// Host, tests (CoopHarness @waitguests, which clears LeaveCounts at its start): GuestsOnAvenger(Count) now, or right
// after guests left at a roll call's end since then. The count can drop and come back between two of the harness's
// checks a second apart: a hello that waited for the roll call takes a gone guest's slot in the same call
// (RollCallDone), and a new connection's hello can follow a frame later (run 20261201-034852-test_login_after_block:
// 0.02 s). A join cannot pass unseen: its guest loads the Avenger for seconds before GuestsOnAvenger holds.
static function bool GuestsReached(int Count)
{
	return GuestsOnAvenger(Count) || (default.LeaveCounts & (1 << Count)) != 0;
}

// CoopLink.Tick, host: ends the roll call once RollCallSeconds have passed on the wall clock, which a map change leaves
// alone (each map's WorldInfo.RealTimeSeconds starts from 0). The clock counts whole seconds: the roll call never ends
// sooner than RollCallSeconds after it started.
// A guest that loads a map handles no command until its load and the first seconds on the new map are over (3.4 s
// after the Avenger load in run 20261130-233500-test_staleslot_secondguest-ctevoqnz), so it cannot answer while it
// loads. The roll call does not end while a guest that has not answered loads, and it ends RollCallSeconds after the
// load at the earliest. A game that crashed or hangs in a load keeps its loading flag, so the roll call waits at most
// RollCallLoadSeconds from the load's start; the guest then counts as silent. A guest whose own connection closed
// (ClosedSlots) gets no wait: it cannot answer. A guest whose game announced a movie, a load or a large apply
// (CoopHeartbeat.Busy) cannot answer before its end either, and keeps its slot: no one waits for it, and the heartbeat
// judges it by its phase's bound (RollCallDone). Only a restarted game that claims its slot (CoopJoin.WaitWants) waits
// for it, up to that bound.
// The end is set RollCallSeconds ahead (RollCall, and each wait here), and the 1 s timer reads it seconds later, long
// before Since would fold it (12 h).
static function Tick()
{
	local int Slot, Age;

	if (default.RollToken == 0 || class'CoopDropWait'.static.Since(int(default.RollUntil)) <= 0)
	{
		return;
	}
	foreach default.ConnectedSlots(Slot)
	{
		if (default.RollReplies.Find(Slot) != INDEX_NONE || default.ClosedSlots.Find(Slot) != INDEX_NONE)
		{
			continue;
		}
		if (class'CoopHeartbeat'.static.Busy(Slot))
		{
			if (class'CoopJoin'.default.WaitWants.Find(Slot) == INDEX_NONE)
			{
				continue;
			}
			default.RollUntil = class'CoopMissionLoading'.static.ClockSeconds() + default.RollCallSeconds;
			return;
		}
		if (Slot >= class'CoopRoster'.default.LoadingFlags.Length || class'CoopRoster'.default.LoadingFlags[Slot] == 0)
		{
			continue;
		}
		// Since folds an age into -12 h to +12 h: a start more than 12 h old reads negative
		Age = class'CoopDropWait'.static.Since(class'CoopRoster'.default.LoadingSince[Slot]);
		if (Age >= 0 && Age < default.RollCallLoadSeconds)
		{
			default.RollUntil = class'CoopMissionLoading'.static.ClockSeconds() + default.RollCallSeconds;
			return;
		}
	}
	RollCallDone();
}

// The roll call's time is up. Hellos that waited for it get their slots after the gone guests left.
static function RollCallDone()
{
	local array<int> Gone, Closed;
	local int Slot;

	default.RollToken = 0;
	Closed = default.ClosedSlots;
	default.ClosedSlots.Length = 0;
	foreach default.ConnectedSlots(Slot)
	{
		if (default.RollReplies.Find(Slot) != INDEX_NONE)
		{
			continue;
		}
		if (Closed.Find(Slot) == INDEX_NONE && class'CoopHeartbeat'.static.Busy(Slot))
		{
			`log("roll call: player" @ Slot @ "did not answer and stays: no word for"
				@ class'CoopHeartbeat'.static.Silence(class'CoopHeartbeat'.default.Slots.Find(Slot))
				$ "; the heartbeat waits for it",, 'CoopRole');
			continue;
		}
		Gone.AddItem(Slot);
	}
	foreach Gone(Slot)
	{
		GuestGone(Slot);
		class'CoopSteamJoin'.static.HostGuestGone(Slot);
	}
	class'CoopSession'.static.GuestsGone(Gone);
	if (Gone.Length > 0 && GuestsOnAvenger(default.ConnectedSlots.Length))
	{
		default.LeaveCounts = default.LeaveCounts | (1 << default.ConnectedSlots.Length);
	}
	// first: a hello that waited for this roll call may get a gone guest's slot (RollCallEnded), and the history batch in
	// flight would wait for that slot's answer to its mark, which the new guest sent before it had a slot (run
	// 20261130-223642-test_guestrestart_silentholder: the transfer waited until the guest's watchdog reconnected)
	class'CoopHistoryPacer'.static.ForgetLeftPeers();
	class'CoopJoin'.static.RollCallEnded();
}

// Host: guest Slot has no game on this host's connections any more (RollCallDone, ClosedGuestBack).
static function GuestGone(int Slot)
{
	default.ConnectedSlots.RemoveItem(Slot);
	if (class'CoopDropWait'.static.GuestLeft(Slot))
	{
		`log("guest slot" @ Slot @ "disconnected; its soldiers wait for it in the mission",, 'CoopRole');
	}
	else
	{
		`log("guest slot" @ Slot @ "disconnected; the host controls its soldiers",, 'CoopRole');
	}
	class'CoopPresence'.static.PlayerLeft(Slot);
	class'CoopTacticalNet'.static.OnGuestGone(Slot);
	if (class'CoopSession'.static.InTactical() && CoopTacticalRuleset(`TACTICALRULES) != none)
	{
		CoopTacticalRuleset(`TACTICALRULES).OnGuestDisconnected(Slot);
	}
}

// CoopJoin.AnswerHello, host, in a mission: the game of Slot says hello again while the roll call for its own closed
// connection runs. That game left the mission map with the connection and loads the mission again, so its slot leaves
// now as at the roll call's end (its soldiers wait for it in a drop wait), and its hello then takes the slot back as a
// returning player's hello does after the roll call. Counted as present, it got a launch wait as a new join: the host
// said it was loading, not that it dropped, and never that it was back (run
// 20261209-054705-test_heartbeat_guest_unheard-vpmnosh_: its hello came 6.06 s after its close, before the roll call's
// end). The connection that closed has left the network manager's list, so there is no Steam entry to close
// (CoopSteamJoin.HostGuestGone), and that hello came on the guest's new connection.
static function ClosedGuestBack(int Slot)
{
	local array<int> Gone;

	default.ClosedSlots.RemoveItem(Slot);
	GuestGone(Slot);
	Gone.AddItem(Slot);
	class'CoopSession'.static.GuestsGone(Gone);
	class'CoopHistoryPacer'.static.ForgetLeftPeers();
}

// (before the roll call, kept for reference: mapping by connection index)
static function ConnectionClosedByIndex(int ConnectionIdx)
{
	local int Slot;

	if (ConnectionIdx >= 0 && ConnectionIdx < default.ConnectionSlots.Length && default.ConnectionSlots[ConnectionIdx] > 0)
	{
		Slot = default.ConnectionSlots[ConnectionIdx];
		default.ConnectionSlots[ConnectionIdx] = -1;
		default.ConnectedSlots.RemoveItem(Slot);
		`log("guest slot" @ Slot @ "disconnected; the host controls its soldiers",, 'CoopRole');
		class'CoopTacticalNet'.static.OnGuestGone(Slot);
		if (class'CoopSession'.static.InTactical() && CoopTacticalRuleset(`TACTICALRULES) != none)
		{
			CoopTacticalRuleset(`TACTICALRULES).OnGuestDisconnected(Slot);
		}
	}
	if (!`XCOMNETMANAGER.HasConnections())
	{
		default.ConnectedSlots.Length = 0;
		default.ConnectionSlots.Length = 0;
	}
}

// Who gives orders to a soldier owned by Owner: the owner, or the host while that guest does not play
// (CoopDropWait.GuestPlays). On a guest machine the host's connection list is unknown, so a guest controls
// exactly its own slot.
static function int ControllerOf(int UnitOwner)
{
	if (UnitOwner <= class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	if (IsHost() && !class'CoopDropWait'.static.GuestPlays(UnitOwner))
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return UnitOwner;
}
