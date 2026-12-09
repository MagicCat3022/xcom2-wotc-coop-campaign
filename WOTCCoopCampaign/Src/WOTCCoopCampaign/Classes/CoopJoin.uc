//---------------------------------------------------------------------------------------
//  FILE:    CoopJoin.uc
//  PURPOSE: Join flow.
//           Always: the host greets a new connection with "CoopWelcome"; a guest without a slot
//             answers "CoopHello"(nonce, wanted slot, player name, native status: CoopNative.HelloText, which the host
//             logs); the host picks the wanted slot if free, else
//             the slot that player name had in this campaign (CoopSaveTags.SlotOfPlayer: a guest that rejoins by a new
//             Steam invite asks for none), else the lowest free one (1-3) whose guest it does not expect back, and
//             answers "CoopSlotFor"(nonce, slot).
//             A wanted slot that a connected guest holds may be the claimant's own, held by its old game that hangs:
//             the claimant waits for a roll call (CoopRole), and gets that slot when its holder does not answer.
//             The host then closes the holder's connection. With its hello a guest sends its nonce as an engine sync
//             point, which the host's engine writes into that guest's connection entry (CurrentSyncPoint): the
//             entry with the holder's nonce is the holder's connection. Co-op uses no other sync point (only the
//             multiplayer tactical ruleset waits on them). A holder that answers is a live game, so the claimant is
//             another player, such as one who remembers that slot from another campaign of this host.
//             Remote commands reach every connection, so only the guest with that nonce takes it. A guest that does
//             not get the counted slot it claims is a new player: its slot raises the campaign's PlayerCount when it
//             is at or above it (CoopHostActions.CountPlayer), once the join goes on (AdmitGuest).
//           With bGateJoinOnMods (XComCoopCampaign.ini), the mod check comes first:
//             host: partner joined -> send our mod list (CoopModCheck); its hello gives it a slot, nothing more
//             guest: compare -> "CoopModsResult"(match, diff, nonce); a guest that already has a slot does not
//                   answer
//             host: match from a join waiting for its check -> AdmitGuest (in a mission: the
//                   mission history); on the Avenger the campaign history goes out at once, or
//                   JoinCoalesceSeconds later while other joins are under way: one send for guests joining
//                   together (CoopLink.ScheduleJoinSend); any other answer sends nothing;
//                   no match -> the slot is free again and "CoopJoinRefused"(diff, nonce): no history is
//                   sent, since a history holding objects of a mod class the guest lacks may not load at
//                   all; the refused guest disconnects.
//             Every history goes to every connection, so the host holds a campaign or mission history until every
//             connection is a guest whose mods matched (AllConnectionsApproved; CoopTacticalNet.HoldSend), and a
//             guest whose own comparison failed ignores histories (RefusedHere).
//           The engine's join (OnPlayerJoined, on its control channel) and the host's commands (on the XCom channel) keep
//             no order between them: with packets out of order the welcome and the mod list can come first. The
//             guest's network manager then has no connection in Connections yet, and SendRemoteCommand sends to
//             nobody without a word (JoinCame). The guest holds its hello (bHelloDue) and its mod answer
//             (CoopModCheck.bAnswerAtJoin) until the join.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopJoin extends Object config(CoopCampaign);

const MAX_LISTED_MODS = 10;    // per list of the refusal screen (CoopModsScreen); more show as "and N more"

var config bool bGateJoinOnMods;
var config bool bInited;            // config only so the default may be written
var config array<int> ApprovalNonces;    // host: joins (hello nonces) whose answer to our mod list has not come yet
var config bool bRefused;           // set on both sides when a join was refused
var config int PendingConnectionIdx;    // host: last accepted connection (kept for logs)
var config int JoinNonce;                 // guest: this process's join nonce (0 = not made yet)
var config array<int> HelloNonces;      // host: guests by nonce ...
var config array<int> HelloSlots;       // ... and the slot each got
var config array<int> HelloClosed;      // ... and ClosedCount at that hello
var config int ClosedCount;             // host: connections closed so far
var config array<int> NewPlayerSlots;   // host: slots given to new players since the last load of a campaign
var config array<int> WaitNonces;      // host: hellos that wait for a roll call ...
var config array<int> WaitWants;       // ... the slot each claims ...
var config array<int> WaitMods;        // ... its answer to our mod list (0 = none yet, 1 = match, -1 = differ) ...
var config array<string> WaitDiffs;    // ... and the difference in that answer
var config bool bHelloDue;              // guest: a welcome came before the engine's join: the hello goes out at the join

static function Init()
{
	local CoopJoin Join;
	local XComGameStateNetworkManager NetMgr;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.PendingConnectionIdx = -1;
	class'CoopModCheck'.static.Init();
	class'CoopTacticalNet'.static.Init();    // guests must hear "CoopLoadMission" while still on the Avenger
	class'CoopPing'.static.Init();
	class'CoopChat'.static.Init();
	class'CoopTurnBanner'.static.Init();
	class'CoopDropWait'.static.Init();
	class'CoopLeaving'.static.Init();
	class'CoopHeartbeat'.static.Init();
	class'CoopSharedMovie'.static.Init();
	class'CoopGuestLogLink'.static.Init();
	class'CoopSteamJoin'.static.Init();    // only when bSteamInvites
	class'CoopMirrorKeeper'.static.Init();    // before the first connection builds its mirrors
	Join = new class'CoopJoin';
	NetMgr = `XCOMNETMANAGER;
	NetMgr.AddNotifyAcceptedConnectionDelegate(Join.OnAcceptedConnection);
	NetMgr.AddPlayerJoinedDelegate(Join.OnPlayerJoined);
	NetMgr.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	NetMgr.AddReceiveRemoteCommandDelegate(Join.OnRemoteCommand);
}

function OnAcceptedConnection(int ConnectionIdx)
{
	default.PendingConnectionIdx = ConnectionIdx;
	if (!class'CoopRoster'.static.GuestSide())
	{
		class'CoopRole'.static.ConnectionAccepted(ConnectionIdx);
	}
}

function OnPlayerJoined(string RequestURL, string Address, const UniqueNetId UniqueId, bool bSupportsAuth)
{
	local array<byte> Params;

	if (class'CoopRole'.static.IsGuest())
	{
		class'CoopLink'.default.AttemptAt = 0;    // the host answered this game's connection attempt (CoopLink.Tick)
		if (default.bHelloDue)
		{
			`log("the engine's join came after the host's welcome: the held hello goes out",, 'CoopJoin');
			SendHello();
		}
		class'CoopModCheck'.static.SendAnswerAtJoin();
		return;
	}
	// Remote commands reach every connection and the host cannot tell which connection sent one, so the
	// slot is agreed by a nonce: the new guest answers "CoopWelcome" with "CoopHello"(nonce, wanted slot)
	// and takes only a "CoopSlotFor" naming its own nonce. (A broadcast "CoopAssignSlot"(slot) gave two
	// guests reconnecting at the same moment the same slot, run mission3-20261112-182510.)
	`XCOMNETMANAGER.SendRemoteCommand("CoopWelcome", Params);
	`log("partner joined: waiting for its hello",, 'CoopJoin');

	if (default.bGateJoinOnMods)
	{
		default.bRefused = false;
		`log("checking mods before sending the campaign",, 'CoopJoin');
		class'CoopModCheck'.static.SendList();
	}
}

// Guest: "CoopHello"(nonce, wanted slot, player name, native status), the answer to the host's welcome.
static function SendHello()
{
	local array<byte> Params;

	default.bHelloDue = false;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(MyNonce(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopLink'.default.WantSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(class'CoopRoster'.static.LocalName(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(class'CoopNative'.static.HelloText(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopHello", Params);
	`XCOMNETMANAGER.SendSyncPoint(MyNonce());    // marks our connection's entry on the host (RollCallEnded)
}

// Guest: the engine's join came. The join adds the host's connection to the network manager's Connections (XCom2.exe
// +0xdf104a, before the PlayerJoined delegates at +0xdf1184), and SendRemoteCommand sends only to those (+0xe02630).
// IsGuest is true earlier: it tells only that a client net driver exists, from CreateClient on (+0xddb850).
static function bool JoinCame()
{
	return `XCOMNETMANAGER.Connections.Length > 0;
}

// Host: "CoopHello"(nonce, wanted slot, player name, native status).
static function HostOnHello(array<byte> RawParams)
{
	local int Nonce, Want;
	local string PlayerName, NativeText;

	Nonce = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Want = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	PlayerName = (RawParams.Length > 0) ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams) : "";
	NativeText = (RawParams.Length > 0) ? class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams) : "";
	if (class'CoopRole'.static.IsGuest() || default.WaitNonces.Find(Nonce) != INDEX_NONE)
	{
		return;    // a guest that waits for a roll call said hello twice (two welcomes): it gets one answer
	}
	class'CoopNative'.static.NoteGuest(PlayerName, NativeText);
	if (Want <= 0 && PlayerName != "")
	{
		Want = class'CoopSaveTags'.static.SlotOfPlayer(PlayerName);
		if (Want > 0)
		{
			`log("partner" @ PlayerName @ "asks for no slot; it had player slot" @ Want @ "in this campaign"
				@ "(" $ class'CoopSaveTags'.static.SlotSourceOfPlayer(PlayerName) $ ")",, 'CoopJoin');
		}
		else
		{
			`log("partner" @ PlayerName @ "asks for no slot and is not among this campaign's players",, 'CoopJoin');
		}
	}
	AnswerHello(Nonce, Want, false);
}

// Host: the slot for a hello. bRollCallDone: the roll call this hello waited for has ended.
static function AnswerHello(int Nonce, int Want, bool bRollCallDone)
{
	local array<byte> Params;
	local int Slot, Idx, i;
	local XComGameState_CoopCampaign Coop;

	// a slot remembered from another campaign may not exist in this one; a slot this host gave a new player does (a
	// guest that joined a running mission, which the campaign counts only from its next hello on the Avenger: CountPlayer)
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop != none && Want >= Coop.PlayerCount && default.NewPlayerSlots.Find(Want) == INDEX_NONE)
	{
		`log("slot choice: the asked player slot" @ Want @ "is not in this campaign of" @ Coop.PlayerCount @ "players"
			@ "(new players' slots" @ class'CoopLink'.static.SlotList(default.NewPlayerSlots) $ "): it asks for none",, 'CoopJoin');
		Want = 0;
	}
	Idx = default.HelloNonces.Find(Nonce);
	if (Idx != INDEX_NONE && class'CoopRole'.default.ConnectedSlots.Find(default.HelloSlots[Idx]) != INDEX_NONE
		&& default.HelloClosed[Idx] == default.ClosedCount)
	{
		Slot = default.HelloSlots[Idx];    // the same guest said hello twice (two welcomes): same answer
	}
	else
	{
		if (Idx != INDEX_NONE && class'CoopRole'.default.ConnectedSlots.Find(default.HelloSlots[Idx]) != INDEX_NONE)
		{
			// The same game process again after a connection closed: it lost its connection and reconnected
			// before the roll call for the old one ended (soak-20261114: the host's 98 s movie after the first
			// mission sent nothing, the guest timed out and came back). Same slot; it counts as present. In a mission
			// a game whose own connection closed left the mission map with it: its slot leaves first, as at the roll
			// call's end (CoopRole.ClosedGuestBack).
			Slot = default.HelloSlots[Idx];
			if (class'CoopLink'.default.bMissionRunning && class'CoopRole'.default.ClosedSlots.Find(Slot) != INDEX_NONE)
			{
				`log("partner reconnected before the roll call for its closed connection ended: player" @ Slot
					@ "left the mission with that connection",, 'CoopJoin');
				class'CoopRole'.static.ClosedGuestBack(Slot);
			}
			`log("partner reconnected: player slot" @ Slot,, 'CoopJoin');
		}
		else
		{
			if (!bRollCallDone && Want > 0 && class'CoopRole'.default.ConnectedSlots.Find(Want) != INDEX_NONE)
			{
				WaitForRollCall(Nonce, Want);
				return;
			}
			Slot = (Want > 0 && Want < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS && class'CoopRole'.default.ConnectedSlots.Find(Want) == INDEX_NONE)
				? Want : class'CoopRole'.static.FreeGuestSlot();
			LogSlotChoice(Want, Slot);
			// A guest that gets the counted slot it claims is a returning player. Any other guest is a new player, also
			// one whose claimed slot a live game keeps (it answered the roll call): its slot counts, and the claim of
			// it holds at the guest's next hello. The slot's last player's name is not this player's: the roster names
			// the slot until the new player's own name comes (CoopName). Nor is the new player the one the host played
			// the soldiers for (CoopDropWait.NewPlayer).
			if ((Coop == none || Want != Slot) && Slot > 0)
			{
				class'CoopRoster'.default.PlayerNames[Slot] = "";
				class'CoopDropWait'.static.NewPlayer(Slot);
				if (default.NewPlayerSlots.Find(Slot) == INDEX_NONE)
				{
					default.NewPlayerSlots.AddItem(Slot);
				}
			}
		}
		if (Slot < 0)
		{
			`log("partner said hello but all guest slots are taken",, 'CoopJoin');
			return;
		}
		// the slot is this guest's: an older hello that had it no longer gets it back as a reconnect, and no mods
		// answer of that hello holds a send (AllConnectionsApproved)
		for (i = 0; i < default.HelloSlots.Length; i++)
		{
			if (i != Idx && default.HelloSlots[i] == Slot)
			{
				default.HelloSlots[i] = -1;
				default.ApprovalNonces.RemoveItem(default.HelloNonces[i]);
			}
		}
		if (Idx == INDEX_NONE)
		{
			default.HelloNonces.AddItem(Nonce);
			default.HelloSlots.AddItem(Slot);
			default.HelloClosed.AddItem(default.ClosedCount);
		}
		else
		{
			default.HelloSlots[Idx] = Slot;
			default.HelloClosed[Idx] = default.ClosedCount;
		}
		class'CoopRole'.static.SlotConnected(Slot, -1);
		class'CoopRole'.static.MarkPresent(Slot);
		`log("partner joined: player slot" @ Slot @ "(wanted" @ Want $ ")",, 'CoopJoin');
		if (default.bGateJoinOnMods)
		{
			// the join goes on (a history) once its mods match: OnModsResult
			if (default.ApprovalNonces.Find(Nonce) == INDEX_NONE)
			{
				default.ApprovalNonces.AddItem(Nonce);
			}
		}
		else
		{
			AdmitGuest(Slot);
		}
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Nonce, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSlotFor", Params);
}

// Host, AnswerHello: why a hello got its slot, the asked one or the lowest free one with the reason each lower slot was
// passed over. A slot whose player the host expects back (its soldiers wait for it in a mission, or it was in the
// mission being built or left) goes to no other player: in the live game of 2026-12-06 a rejoining player who asked for
// no slot got slot 2 because slot 1 waited for him, and the log said only "(wanted 0)".
static function LogSlotChoice(int Want, int Slot)
{
	local string Passed;
	local int i;

	if (Want > 0 && Slot == Want)
	{
		`log("slot choice: player slot" @ Slot @ "as asked",, 'CoopJoin');
		return;
	}
	for (i = 1; i < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS && (Slot < 0 || i < Slot); i++)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(i) != INDEX_NONE)
		{
			Passed $= (Passed == "" ? "" : ", ") $ "slot" @ i @ "is connected";
		}
		else if (class'CoopDropWait'.static.IsAwaited(i))
		{
			Passed $= (Passed == "" ? "" : ", ") $ "slot" @ i $ "'s soldiers wait for its player";
		}
		else if (class'CoopRoster'.static.ExpectedBack(i))
		{
			Passed $= (Passed == "" ? "" : ", ") $ "slot" @ i $ "'s player was in the mission and is expected back";
		}
	}
	if (Passed == "")
	{
		Passed = "none";
	}
	if (Want > 0)
	{
		`log("slot choice: the asked player slot" @ Want @ "is not free: the lowest free slot" @ Slot $ "; passed over:" @ Passed,, 'CoopJoin');
	}
	else
	{
		`log("slot choice: no slot asked: the lowest free slot" @ Slot $ "; passed over:" @ Passed,, 'CoopJoin');
	}
}

// Host: a hello that claims a slot a connected guest holds. That guest may be the claimant's old game, which hangs or
// died before the host noticed: a game that restarts and joins again. The claimant gets no slot and no history until
// the roll call ends (RollCallEnded), and none when its connection closes first (OnConnectionClosed). A roll call
// already running decides too.
static function WaitForRollCall(int Nonce, int Want)
{
	default.WaitNonces.AddItem(Nonce);
	default.WaitWants.AddItem(Want);
	default.WaitMods.AddItem(0);
	default.WaitDiffs.AddItem("");
	if (class'CoopRole'.default.RollToken == 0)
	{
		class'CoopRole'.static.RollCall();
	}
	`log("partner said hello for slot" @ Want $ ", which a connected guest holds: it waits for roll call"
		@ class'CoopRole'.default.RollToken,, 'CoopJoin');
}

// CoopRole.RollCallDone, host: the hellos that waited for the roll call get their slots, the claimed slot when its
// holder did not answer, else a free one. A mods answer that came during the wait applies now.
// A holder that did not answer hangs or died. Its connection stays in the network manager's list until the engine's
// time-out (InitialConnectTimeout, 360 s), and the host holds every history while it does (AllConnectionsApproved), so
// the host closes every connection whose entry holds the nonce of the holder's hello.
static function RollCallEnded()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Nonces, Wants, Mods;
	local array<string> Diffs;
	local int i, Holder, Conn;

	NetMgr = `XCOMNETMANAGER;
	Nonces = default.WaitNonces;
	Wants = default.WaitWants;
	Mods = default.WaitMods;
	Diffs = default.WaitDiffs;
	default.WaitNonces.Length = 0;
	default.WaitWants.Length = 0;
	default.WaitMods.Length = 0;
	default.WaitDiffs.Length = 0;
	for (i = 0; i < Nonces.Length; i++)
	{
		Holder = default.HelloSlots.Find(Wants[i]);
		if (Holder != INDEX_NONE && class'CoopRole'.default.ConnectedSlots.Find(Wants[i]) == INDEX_NONE)
		{
			for (Conn = NetMgr.Connections.Length - 1; Conn >= 0; Conn--)
			{
				if (NetMgr.Connections[Conn].CurrentSyncPoint == default.HelloNonces[Holder])
				{
					`log("the old game of player" @ Wants[i] @ "did not answer the roll call: closing its connection" @ Conn,, 'CoopJoin');
					class'CoopRole'.static.CloseConnection(Conn);
				}
			}
		}
		AnswerHello(Nonces[i], Wants[i], true);
		if (Mods[i] != 0)
		{
			OnModsResult(Mods[i] > 0, Diffs[i], Nonces[i]);
		}
	}
}

// Host: player Slot's join goes on (its mods matched, or the check is off). A new player's slot counts before CoopLink
// sends a history, so the history holds the count.
static function AdmitGuest(int Slot)
{
	class'CoopDropWait'.static.JoinAccepted(Slot);
	if (default.NewPlayerSlots.Find(Slot) != INDEX_NONE)
	{
		class'CoopHostActions'.static.CountPlayer(Slot);
	}
	class'CoopLink'.static.HostGuestJoined(Slot);
}

// Host: every open connection is a guest whose mods matched (always true without the check). False while a join's
// check runs (from its connection to its answer), while a refused guest is still connected, and while a hello waits for
// a roll call. A connection that never logs in counts until CoopRole.DropStrangers takes it off the list, at most
// CoopRole.LOGIN_SECONDS.
// The count of guests counts slots: a guest whose connection closed keeps its slot until the roll call ends, and a
// waiting hello's connection has none (run 20261130-223642-test_guestrestart_silentholder: the held mission history
// went to a claimant 2 s before its slot), so each waiting hello takes one off.
static function bool AllConnectionsApproved()
{
	local int Nonce, Approved;

	if (!default.bGateJoinOnMods || class'CoopRole'.static.IsGuest())
	{
		return true;
	}
	Approved = class'CoopRole'.default.ConnectedSlots.Length - default.WaitNonces.Length;
	foreach default.ApprovalNonces(Nonce)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(default.HelloSlots[default.HelloNonces.Find(Nonce)]) != INDEX_NONE)
		{
			Approved--;
		}
	}
	return `XCOMNETMANAGER.Connections.Length <= Approved;
}

// Host: a join has no answer to its mod check yet, waits for a roll call, or holds a connection with no approved hello.
// A campaign send for the joins on the Avenger waits for them (CoopLink.ScheduleJoinSend).
static function bool JoinsUnderWay()
{
	return default.ApprovalNonces.Length > 0 || default.WaitNonces.Length > 0 || !AllConnectionsApproved();
}

// Guest: our own comparison of the host's mod list failed, so the host refuses this join (it decides on our answer),
// whether its refusal has arrived or not. The host holds its campaign and mission sends while such a guest is
// connected, but a history can still reach it: in a running mission the host's turn frames go to every connection
// as partial histories, and the engine itself answers a guest that cannot apply one with the whole history
// (OnSendError_RequestNewHistory). Such a guest ignores histories: no ack, no Avenger or mission map with them.
static function bool RefusedHere()
{
	return class'CoopRole'.static.IsGuest() && class'CoopModCheck'.default.bHaveResult && !class'CoopModCheck'.default.bMatch;
}

// Guest: a nonce for this game process, so the host can address our slot.
static function int MyNonce()
{
	local int Y, Mo, Dw, D, H, Mi, S, Ms;

	if (default.JoinNonce == 0)
	{
		class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Y, Mo, Dw, D, H, Mi, S, Ms);
		default.JoinNonce = 1 + Rand(20000) * 100000 + ((Mi * 60 + S) * 1000 + Ms) % 100000;
	}
	return default.JoinNonce;
}

// Host: the slot of the guest on connection ConnectionIdx. The entry's mark is the nonce of its game's hello; -1 when it
// holds no hello's nonce, or that hello's slot passed to a newer hello.
static function int ConnectionSlot(int ConnectionIdx)
{
	local int Hello;

	if (ConnectionIdx < 0 || ConnectionIdx >= `XCOMNETMANAGER.Connections.Length)
	{
		return -1;
	}
	Hello = default.HelloNonces.Find(`XCOMNETMANAGER.Connections[ConnectionIdx].CurrentSyncPoint);
	return Hello != INDEX_NONE ? default.HelloSlots[Hello] : -1;
}

function OnConnectionClosed(int ConnectionIdx)
{
	local int OldSlot, Wait;

	if (class'CoopRole'.static.IsGuest() || class'CoopRole'.default.AssignedSlot > 0)
	{
		// the guest lost the host: it reconnects asking for the same slot (CoopLink)
		OldSlot = class'CoopRole'.default.AssignedSlot;
		class'CoopRole'.default.AssignedSlot = 0;
		class'CoopLink'.static.GuestLostHost(OldSlot);
		return;
	}
	class'CoopRole'.static.ConnectionGone(ConnectionIdx);
	// a connection that never logged in was no player's: no roll call (CoopRoster and CoopSession ignore it too)
	if (class'CoopRole'.static.IsStranger(ConnectionIdx))
	{
		`log("a connection that never logged in closed (connection" @ ConnectionIdx $ "): no player left",, 'CoopJoin');
		return;
	}
	// a guest whose hello waits for a roll call has no slot, so no player left, and its hello gets no answer; the entry
	// holds the nonce it sent as a sync point with that hello
	Wait = default.WaitNonces.Find(`XCOMNETMANAGER.Connections[ConnectionIdx].CurrentSyncPoint);
	if (Wait != INDEX_NONE)
	{
		`log("a guest that waited for roll call" @ class'CoopRole'.default.RollToken @ "left (connection" @ ConnectionIdx $ "): no slot for it",, 'CoopJoin');
		default.WaitNonces.Remove(Wait, 1);
		default.WaitWants.Remove(Wait, 1);
		default.WaitMods.Remove(Wait, 1);
		default.WaitDiffs.Remove(Wait, 1);
		return;
	}
	default.ClosedCount++;
	class'CoopRole'.static.ConnectionClosed(ConnectionIdx, ConnectionSlot(ConnectionIdx));
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local string Diff;
	local int Slot, Nonce;

	if (Command == "CoopWelcome")
	{
		if (!class'CoopRole'.static.IsGuest() || class'CoopRole'.default.AssignedSlot != 0)
		{
			return;
		}
		// run 20261208-112015-test_shared_link[lag60]-a10bg_pq: the welcome at 24.11, the join at 24.12; the hello
		// sent at the welcome went to no connection (the net probe: this guest's XCom channel sent nothing until its
		// mod answer), and the host waited for a hello for good
		if (!JoinCame())
		{
			default.bHelloDue = true;
			`log("welcome before the engine's join: the hello waits for the join",, 'CoopJoin');
			return;
		}
		SendHello();
		return;
	}
	if (Command == "CoopHello")
	{
		HostOnHello(RawParams);
		return;
	}
	if (Command == "CoopSlotFor")
	{
		Nonce = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsGuest() && Nonce == MyNonce() && Slot > 0 && class'CoopRole'.default.AssignedSlot != Slot)
		{
			class'CoopRole'.default.AssignedSlot = Slot;
			`log("the host gave us player slot" @ Slot,, 'CoopJoin');
			class'CoopLink'.static.GuestJoined(Slot);
		}
		return;
	}
	if (Command == "CoopRollCall")
	{
		class'CoopRole'.static.OnRollCall(RawParams);
		return;
	}
	if (Command == "CoopHere")
	{
		class'CoopRole'.static.OnHere(RawParams);
		return;
	}
	if (Command == "CoopSteamId")
	{
		class'CoopSteamJoin'.static.HostOnSteamId(RawParams);
		return;
	}
	if (!default.bGateJoinOnMods)
	{
		return;
	}
	if (Command == "CoopJoinRefused" && class'CoopRole'.static.IsGuest())
	{
		Diff = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Nonce = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (Nonce != MyNonce())
		{
			return;    // another guest's join
		}
		default.bRefused = true;
		class'CoopLink'.default.bJoinRetry = false;    // a refusal is an answer: stop knocking
		class'CoopLink'.default.bTearDownPending = true;    // CoopLink.Tick disconnects, outside this callback
		class'CoopLinkTimer'.static.Ensure();
		`log("the host refused the join: mods differ:" @ Diff,, 'CoopJoin');
		class'CoopMissionLoading'.static.End("the host refused the join");    // first: the overlay sits above the dialog
		ShowRefusal(Diff);
	}
}

// Host: a guest's answer to our mod list (parsed by CoopModCheck, the only reader of "CoopModsResult").
static function OnModsResult(bool bMatch, string Diff, int Nonce)
{
	local array<byte> Params;
	local int Slot, Idx;
	local bool bReturnSends;

	if (!default.bGateJoinOnMods || class'CoopRole'.static.IsGuest())
	{
		return;
	}
	Idx = default.WaitNonces.Find(Nonce);
	if (Idx != INDEX_NONE)
	{
		// its hello waits for a roll call: the answer applies once it has a slot (RollCallEnded)
		default.WaitMods[Idx] = bMatch ? 1 : -1;
		default.WaitDiffs[Idx] = Diff;
		return;
	}
	if (default.ApprovalNonces.Find(Nonce) == INDEX_NONE)
	{
		`log("mods answer from no join waiting for one: ignored",, 'CoopJoin');
		return;
	}
	default.ApprovalNonces.RemoveItem(Nonce);
	Slot = default.HelloSlots[default.HelloNonces.Find(Nonce)];
	if (bMatch)
	{
		`log("mods match: player" @ Slot @ "is in",, 'CoopJoin');
		bReturnSends = class'CoopLink'.default.bCampaignWait;    // the return from a mission sends the campaign
		AdmitGuest(Slot);
		// In a mission CoopLink sends the mission; the campaign there would replace the pending mission ack, and
		// the guest would never get "CoopLoadMission" (two-PC play test 2026-11-19).
		if (!class'CoopSession'.static.InTactical() && !bReturnSends)
		{
			// One send for guests joining together, as joins without the check get (CoopLink.ScheduleJoinSend).
			// Every send goes to every guest, and a whole history that starts while a guest still receives the
			// previous one breaks that guest's receive: the host drops its connection.
			`log("mods match: sending the campaign history" @ class'CoopLink'.static.SendInWords(
				class'CoopLink'.static.ScheduleJoinSend()),, 'CoopJoin');
		}
	}
	else
	{
		default.bRefused = true;
		class'CoopRole'.default.ConnectedSlots.RemoveItem(Slot);
		`log("join refused, partner's mods differ (from the partner's side: - = they lack it, + = only they have it):" @ Diff,, 'CoopJoin');
		`log("player" @ Slot @ "refused: its slot is free again",, 'CoopJoin');
		class'CoopRoster'.static.JoinRefused(Slot, Diff);
		class'CoopSyncData'.static.SendHostList();    // the guest saves it for CoopSync, before the refusal arrives
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Diff, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Nonce, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopJoinRefused", Params);
	}
}

static function ShowRefusal(string Diff)
{
	local XComPresentationLayerBase Pres;
	local CoopModsScreen Screen;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none)
	{
		return;
	}
	Screen = Pres.Spawn(class'CoopModsScreen', Pres);
	Screen.Diff = Diff;
	Pres.ScreenStack.Push(Screen);
}

// The sentence for a different build of this mod ("" when the builds are the same or unknown); BuildsLine adds the
// builds' ids, in small print.
static function string VersionLine(string HostBuild, string YourBuild)
{
	if (HostBuild == "" && YourBuild == "")
	{
		return "";
	}
	return "Your co-op mod is a different build from the host's. Both players need the same version.";
}

// The two build ids under VersionLine: "Your build: 5e6f7a8b. Host's build: 1a2b3c4d."
static function string BuildsLine(string HostBuild, string YourBuild)
{
	return "Your build:" @ (YourBuild == "" ? "unknown" : YourBuild) $ ". Host's build:" @ (HostBuild == "" ? "unknown" : HostBuild) $ ".";
}

// The sentence for two versions of the Community Highlander, both named ("" when they are the same or unknown)
static function string ChlLine(string HostChl, string YourChl)
{
	if (HostChl == "" && YourChl == "")
	{
		return "";
	}
	return "Your X2WOTCCommunityHighlander is version" @ (YourChl == "" ? "unknown" : YourChl) $ ", the host's is version"
		@ (HostChl == "" ? "unknown" : HostChl) $ ". Both players need the same version.";
}

// The guest's comparison (CoopModCheck.Compare) as two lists of names: the host's mods the guest lacks ("-") and the
// guest's mods the host lacks ("+"). A name can hold spaces: this mod's build entry, "WOTCCoopCampaign build X", and
// the Community Highlander's, "X2WOTCCommunityHighlander version 1.32.0".
static function SplitDiff(string Diff, out array<string> HostHas, out array<string> GuestHas)
{
	local array<string> Words;
	local string Word;
	local bool bHostHas;

	Words = SplitString(Diff, " ", true);
	foreach Words(Word)
	{
		if (Left(Word, 1) == "-" || Left(Word, 1) == "+")
		{
			bHostHas = Left(Word, 1) == "-";
			if (bHostHas)
			{
				HostHas.AddItem(Mid(Word, 1));
			}
			else
			{
				GuestHas.AddItem(Mid(Word, 1));
			}
		}
		else if (bHostHas && HostHas.Length > 0)
		{
			HostHas[HostHas.Length - 1] = HostHas[HostHas.Length - 1] @ Word;
		}
		else if (!bHostHas && GuestHas.Length > 0)
		{
			GuestHas[GuestHas.Length - 1] = GuestHas[GuestHas.Length - 1] @ Word;
		}
	}
}

// Removes this mod's build entry from Names and returns its build ("" when Names has none).
static function string TakeBuild(out array<string> Names)
{
	return TakeEntry(Names, class'CoopModCheck'.const.BUILD_PREFIX);
}

// Removes the Community Highlander's version entry from Names and returns its version ("" when Names has none).
static function string TakeChl(out array<string> Names)
{
	return TakeEntry(Names, class'CoopModCheck'.const.CHL_PREFIX);
}

static function string TakeEntry(out array<string> Names, string Prefix)
{
	local string Value;
	local int i;

	for (i = 0; i < Names.Length; i++)
	{
		if (Left(Names[i], Len(Prefix)) == Prefix)
		{
			Value = Mid(Names[i], Len(Prefix));
			Names.Remove(i, 1);
			return Value;
		}
	}
	return "";
}

// The rows of one list of the refusal screen: at most MAX_LISTED_MODS names, then "and N more".
static function array<string> Listed(array<string> Names)
{
	local array<string> Rows;
	local int i;

	for (i = 0; i < Min(Names.Length, MAX_LISTED_MODS); i++)
	{
		Rows.AddItem(Names[i]);
	}
	if (Names.Length > MAX_LISTED_MODS)
	{
		Rows.AddItem("and" @ (Names.Length - MAX_LISTED_MODS) @ "more");
	}
	return Rows;
}
