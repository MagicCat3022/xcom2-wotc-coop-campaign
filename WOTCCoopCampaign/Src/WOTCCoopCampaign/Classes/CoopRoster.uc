//---------------------------------------------------------------------------------------
//  FILE:    CoopRoster.uc
//  PURPOSE: Who is in the co-op game, by name, and in what state, for the player panel (CoopPlayersPanel) and the
//           join / leave / reconnect toasts.
//           Names: every machine sends "CoopName"(slot, name) once it has a slot and every 10 s; the name is the
//           player's own (PlayerReplicationInfo.PlayerName: the Steam name when Steam runs).
//           States: the host works them out every second (CoopLink.Tick): connected (in CoopRole.ConnectedSlots),
//           reconnecting (not connected, but expected back: the connection is closed while a mission is built or
//           on the way back to the Avenger), left (known, not connected, not expected). It sends the roster
//           ("CoopRoster") when it changes and every 10 s. Every machine compares each roster with the last one
//           and shows a toast for what changed. While the mission waits for a player (the connection closed for the
//           mission's build, or CoopDropWait), CoopDropWait's box and news tell where that player is: the roster gives
//           no "is reconnecting" or "is back" toast for it.
//           A plain Object; the state lives in class defaults (they survive map changes).
//---------------------------------------------------------------------------------------
class CoopRoster extends Object config(CoopCampaign);

const MAX_PLAYERS = 4;
const RESEND_SECONDS = 10;
const MAX_NAME_CHARS = 24;   // ShortName: a longer name ends in "..."

// PS_, not STATE_: inside this class the bare names STATE_CONNECTED... meant another value (connected rows were
// stored as 4 while CoopPlayersPanel compared with class'CoopRoster'.const.STATE_CONNECTED, 1: avengerfeed 2026-11-18)
const PS_NONE = 0;
const PS_CONNECTED = 1;
const PS_RECONNECTING = 2;
const PS_LEFT = 3;
const PS_LOADING = 4;      // connected, loading a map (a mission, the Avenger): "CoopLoading" .. "CoopLoaded"

// A toast waiting to be shown. Slot: the player whose state it tells (the connection toasts here, CoopDropWait's news of
// a player's soldiers), -1 for the others.
struct CoopToast
{
	var string Text;
	var int Slot;
	var bool bNews;    // CoopDropWait's news (PlayerNews)
};

var config bool bInited;
var config array<string> PlayerNames;      // by slot
var config array<int> PlayerStates;        // by slot (host: worked out; guest: from the host's roster)
var config array<int> WaitedFor;           // by slot: 1 while the mission waits for that player or the host plays its soldiers (host: MissionWaitsFor; guest: from the host's roster)
var config int SentAt;               // clock seconds of the last roster or name send
var config string LastSent;          // the roster as last sent (host)
var config array<CoopToast> Toasts;  // waiting to be shown (CoopToastPanel takes them)
var config array<int> JoinSeenAt;
var config array<int> LoadingFlags;  // host, by slot: 1 while that guest loads a map
var config array<int> LoadingSince;  // host, by slot: wall clock (CoopMissionLoading.ClockSeconds) at which that load started
var config int LiveConnections;      // host: connections logged in and not closed
var config int JoiningConnections;   // host: of those, how many have no guest that loaded a map with our history yet
var config int HoldSince;            // host: clock seconds since merges are held for a loading guest (0 = not holding)    // host, by slot: when a new player first showed as connected (its toast waits for the name)
var config int RefusedSlot;          // host: a guest refused for its mods whose name has not come yet (0 = none)
var config int RefusedAt;            // clock seconds of that refusal
var config string RefusedDiff;       // the guest's comparison in that refusal (CoopModCheck.Compare)
var config string TestName;         // test harness (@playername): this copy's name in place of the game's; it outlives
                                     // map changes, which give the player's PlayerReplicationInfo the Steam name again
var config int TestPlayers;        // test harness (@galleryplayers): this many players show in the roster, the real ones
                                     // and pretend ones in the free slots; 0 = none pretend

static function Init()
{
	local CoopRoster Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.PlayerNames.Length = MAX_PLAYERS;
	default.PlayerStates.Length = MAX_PLAYERS;
	Listener = new class'CoopRoster';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
	`XCOMNETMANAGER.AddNotifyAcceptedConnectionDelegate(Listener.OnAcceptedConnection);
	`XCOMNETMANAGER.AddPlayerJoinedDelegate(Listener.OnPlayerJoined);
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Listener.OnConnectionClosed);
}

// This machine joined a host (and is a guest even while it reconnects). CoopRole.IsGuest() is false while the
// connection is down, which turned a reconnecting guest into "the host" on its own panel (loadshow 2026-11-18).
static function bool GuestSide()
{
	return class'CoopLink'.default.GuestHost != "";
}

// Our own slot, also while a guest reconnects (CoopLink.WantSlot keeps it).
static function int MySlot()
{
	if (GuestSide())
	{
		if (class'CoopRole'.default.AssignedSlot > 0)
		{
			return class'CoopRole'.default.AssignedSlot;
		}
		if (class'CoopLink'.default.WantSlot > 0)
		{
			return class'CoopLink'.default.WantSlot;
		}
	}
	return class'CoopRole'.static.LocalSlot();
}

static function string LocalName()
{
	local PlayerController PC;

	if (default.TestName != "")
	{
		return default.TestName;
	}
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (PC != none && PC.PlayerReplicationInfo != none && PC.PlayerReplicationInfo.PlayerName != "")
	{
		return PC.PlayerReplicationInfo.PlayerName;
	}
	return "";
}

// "Host" / "Player 2": the slot itself (the chat log), and the name of a player whose name is not known.
static function string SlotLabel(int Slot)
{
	if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		return "Host";
	}
	return "Player" @ (Slot + 1);
}

// The player's name, or the slot label when the name is not known yet.
static function string DisplayName(int Slot)
{
	if (Slot >= 0 && Slot < default.PlayerNames.Length && default.PlayerNames[Slot] != "")
	{
		return default.PlayerNames[Slot];
	}
	return SlotLabel(Slot);
}

// The player's name for a label (the turn banner, a ping, the owner buttons, the player panel): at most MAX_NAME_CHARS
// characters, a longer name cut to end in "...".
static function string ShortName(int Slot)
{
	local string PlayerText;

	PlayerText = DisplayName(Slot);
	return Len(PlayerText) > MAX_NAME_CHARS ? Left(PlayerText, MAX_NAME_CHARS - 3) $ "..." : PlayerText;
}

static function string StateText(int PState)
{
	switch (PState)
	{
	case PS_CONNECTED:    return "connected";
	case PS_RECONNECTING: return "rejoining";
	case PS_LEFT:         return "left";
	case PS_LOADING:      return "loading";
	}
	return "";
}

static function int StateOf(int Slot)
{
	if (Slot >= 0 && Slot < default.PlayerStates.Length)
	{
		return default.PlayerStates[Slot];
	}
	return PS_NONE;
}

static function Toast(string Text, optional int Slot = -1)
{
	local CoopToast Entry;

	Entry.Text = Text;
	Entry.Slot = Slot;
	default.Toasts.AddItem(Entry);
	`log("toast:" @ Text,, 'CoopRoster');
}

// CoopDropWait: news of the player in Slot and its soldiers (a drop, its return, a lost turn, the host plays them). It
// is the latest word on that player: the player's toasts still waiting go, and it shows before every toast that is not
// news, in place of the one on screen unless that one is another player's news (CoopToastPanel.Refresh).
static function PlayerNews(int Slot, string Text)
{
	local CoopToast Entry;
	local int i, At;

	for (i = default.Toasts.Length - 1; i >= 0; i--)
	{
		if (default.Toasts[i].Slot == Slot)
		{
			default.Toasts.Remove(i, 1);
		}
	}
	while (At < default.Toasts.Length && default.Toasts[At].bNews)
	{
		At++;
	}
	Entry.Text = Text;
	Entry.Slot = Slot;
	Entry.bNews = true;
	default.Toasts.InsertItem(At, Entry);
	`log("toast:" @ Text,, 'CoopRoster');
}

// Host: CoopJoin refused the guest in Slot because its mods differ (Diff: the guest's comparison). The toast names the
// guest. A new guest sends its name once it has a slot, about a second after the refusal (lab run 2026-11-30), so the
// toast then waits for it.
static function JoinRefused(int Slot, string Diff)
{
	if (Slot < default.PlayerNames.Length && default.PlayerNames[Slot] != "")
	{
		Toast(RefusalText(DisplayName(Slot), Diff));
		return;
	}
	default.RefusedSlot = Slot;
	default.RefusedAt = class'CoopMissionLoading'.static.ClockSeconds();
	default.RefusedDiff = Diff;
}

// The host's refusal toast for the guest PlayerText: "Ann's mods differ: join refused", and when Ann runs another
// build of this mod, both builds, Ann's first: "... (co-op mod version 1a2b3c4d, yours 5e6f7a8b)"; another version of
// the Community Highlander, both versions: "... (X2WOTCCommunityHighlander version 1.31.0, yours 1.32.0)".
static function string RefusalText(string PlayerText, string Diff)
{
	local array<string> HostHas, GuestHas;
	local string Text, HostBuild, GuestBuild, HostChl, GuestChl;

	Text = PlayerText $ "'s mods differ: join refused";
	class'CoopJoin'.static.SplitDiff(Diff, HostHas, GuestHas);
	HostBuild = class'CoopJoin'.static.TakeBuild(HostHas);
	GuestBuild = class'CoopJoin'.static.TakeBuild(GuestHas);
	if (HostBuild != "" || GuestBuild != "")
	{
		Text @= "(co-op mod version" @ GuestBuild $ ", yours" @ HostBuild $ ")";
	}
	HostChl = class'CoopJoin'.static.TakeChl(HostHas);
	GuestChl = class'CoopJoin'.static.TakeChl(GuestHas);
	if (HostChl != "" || GuestChl != "")
	{
		Text @= "(X2WOTCCommunityHighlander version" @ GuestChl $ ", yours" @ HostChl $ ")";
	}
	return Text;
}

// CoopLink.Tick, every second, on every machine once a session is on.
static function Tick()
{
	local int Slot, Now;
	local array<int> NewStates, NewWaitedFor;

	// a guest sends its name as soon as it has a slot, also on the main menu before the campaign arrives (it is not
	// "co-op active" there): the host's join toast waits for it (avengerfeed 2026-11-19: "Player 2 joined as Player 2")
	if (!class'CoopRole'.static.CoopActive() && !(GuestSide() && class'CoopRole'.default.AssignedSlot > 0))
	{
		return;
	}
	Init();
	Now = class'CoopMissionLoading'.static.ClockSeconds();
	SetName(MySlot(), LocalName(), false);
	if (GuestSide())
	{
		if (class'CoopSession'.static.IsConnected() && class'CoopRole'.default.AssignedSlot > 0
			&& (Now - default.SentAt >= RESEND_SECONDS || Now < default.SentAt))
		{
			default.SentAt = Now;
			SendName(class'CoopRole'.default.AssignedSlot, LocalName());
		}
		return;
	}
	// host
	NewStates.Length = MAX_PLAYERS;
	NewWaitedFor.Length = MAX_PLAYERS;
	NewStates[0] = PS_CONNECTED;
	for (Slot = 1; Slot < MAX_PLAYERS; Slot++)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(Slot) != INDEX_NONE)
		{
			NewStates[Slot] = PS_CONNECTED;
			if (Slot < default.LoadingFlags.Length && default.LoadingFlags[Slot] != 0)
			{
				NewStates[Slot] = PS_LOADING;
			}
		}
		else if (ExpectedBack(Slot))
		{
			NewStates[Slot] = PS_RECONNECTING;
		}
		else if (default.PlayerNames[Slot] != "" || StateOf(Slot) != PS_NONE)
		{
			NewStates[Slot] = PS_LEFT;
		}
		NewWaitedFor[Slot] = MissionWaitsFor(Slot) ? 1 : 0;
	}
	ApplyTestPlayers(NewStates);
	Apply(NewStates, NewWaitedFor);
	if (class'CoopSession'.static.IsConnected() && (Encode() != default.LastSent || Now - default.SentAt >= RESEND_SECONDS || Now < default.SentAt))
	{
		default.SentAt = Now;
		default.LastSent = Encode();
		SendRoster();
	}
}

// The pretend names of the test players, by slot.
static function string TestPlayerName(int Slot)
{
	return Slot == 2 ? "Cleo" : "Dan";
}

// The pretend activity of a test player, by slot.
static function string TestPlayerActivity(int Slot)
{
	return Slot == 2 ? "In the Armory" : "On the Geoscape";
}

// Host, in Tick: the free slots below TestPlayers show as connected players with a name and an activity, for the
// gallery's layouts of three and four players. The state is set before Apply sees it, so no "joined" toast shows. A slot
// with a real connection is left alone.
static function ApplyTestPlayers(out array<int> NewStates)
{
	local int Slot;

	for (Slot = 2; Slot < Min(default.TestPlayers, MAX_PLAYERS); Slot++)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(Slot) != INDEX_NONE)
		{
			continue;
		}
		NewStates[Slot] = PS_CONNECTED;
		default.PlayerNames[Slot] = TestPlayerName(Slot);
		default.PlayerStates[Slot] = PS_CONNECTED;
		class'CoopActivity'.static.Note(Slot, TestPlayerActivity(Slot), false, false);
	}
}

// "@galleryplayers N": N players show in the roster. The test players above N go without a "left" toast.
static function SetTestPlayers(int Total)
{
	local int Slot;

	default.TestPlayers = Total;
	for (Slot = Max(2, Total); Slot < Min(MAX_PLAYERS, default.PlayerNames.Length); Slot++)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE && default.PlayerNames[Slot] == TestPlayerName(Slot))
		{
			default.PlayerNames[Slot] = "";
			default.PlayerStates[Slot] = PS_NONE;
			class'CoopActivity'.static.Note(Slot, "", false, false);
		}
	}
	`log("test players:" @ Total,, 'CoopRoster');
}

// A new campaign (CoopLink.ForgetCampaign): the players of the game played before are in none of its toasts or panels.
// The test harness's name and pretend players stay.
static function ForgetPlayers()
{
	default.PlayerNames.Length = 0;
	default.PlayerStates.Length = 0;
	if (default.bInited)
	{
		default.PlayerNames.Length = MAX_PLAYERS;
		default.PlayerStates.Length = MAX_PLAYERS;
	}
	default.WaitedFor.Length = 0;
	default.Toasts.Length = 0;
	default.JoinSeenAt.Length = 0;
	default.LoadingFlags.Length = 0;
	default.LoadingSince.Length = 0;
	default.LastSent = "";
	default.RefusedSlot = 0;
	default.RefusedDiff = "";
}

// Host: a guest that was connected when the connection closed for a mission build or the way back to the
// Avenger, while the host still waits for it; or a guest whose soldiers wait for it in the mission (CoopDropWait).
static function bool ExpectedBack(int Slot)
{
	if (class'CoopDropWait'.static.IsAwaited(Slot))
	{
		return true;
	}
	if (class'CoopLink'.default.MissionSlots.Find(Slot) == INDEX_NONE)
	{
		return false;
	}
	return class'CoopLink'.default.bReopenPending || class'CoopLink'.default.bReturnPending || class'CoopLink'.default.bReopenAfterReturn
		|| class'CoopLink'.default.bCampaignWait
		|| (class'CoopLink'.default.bMissionRunning && !class'CoopLink'.default.bMissionHistorySent);
}

// Host: the mission waits for this guest: the connection is closed while the mission is built, or its soldiers wait for
// it (CoopDropWait); or the host plays its soldiers until it is back. CoopDropWait's notes tell the players of these,
// and Apply shows no toast of its own: after Take over now a second toast said that the guest left the game (run
// 20261207-112724-test_shared_holder_drop-k6t2hkoq: "Bob is away: you play for them", then "Bob left the game").
static function bool MissionWaitsFor(int Slot)
{
	return class'CoopDropWait'.static.IsAwaited(Slot) || class'CoopDropWait'.static.HostPlaysFor(Slot)
		|| (class'CoopLink'.default.bReopenPending && class'CoopLink'.default.MissionSlots.Find(Slot) != INDEX_NONE);
}

// New states for every slot, and whether the mission waits for each player: toasts for the changes, then keep them. No
// toast says that a player the mission waits for reconnects, is back or left: CoopDropWait's notes say what happens to
// it (MissionWaitsFor). A player who joins or comes back can already be loading the Avenger in the first roster that
// lists it: the host sends the campaign at once to a lone join (CoopLink.ScheduleJoinSend), and the guest starts its
// load before the host's next tick. That player gets the same toast as a connected one. A player who was already in
// gets no toast for a map load (run 20261208-173644-test_guestrestart_displaced-hq2qp28q: no machine said that
// player 3 joined).
static function Apply(array<int> NewStates, array<int> NewWaitedFor)
{
	local int Slot, OldState, NewState, Now;
	local bool bWaitedFor, bComesIn;

	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (default.JoinSeenAt.Length < MAX_PLAYERS)
	{
		default.JoinSeenAt.Length = MAX_PLAYERS;
	}
	default.WaitedFor = NewWaitedFor;
	for (Slot = 0; Slot < MAX_PLAYERS; Slot++)
	{
		OldState = StateOf(Slot);
		NewState = NewStates[Slot];
		bWaitedFor = Slot < NewWaitedFor.Length && NewWaitedFor[Slot] != 0;
		if (OldState == NewState || Slot == MySlot())
		{
			continue;
		}
		bComesIn = (NewState == PS_CONNECTED || NewState == PS_LOADING) && OldState != PS_CONNECTED && OldState != PS_LOADING;
		// a new player: wait up to 10 s for its name, so the toast can say who it is
		if (bComesIn && OldState == PS_NONE && default.PlayerNames[Slot] == "")
		{
			if (default.JoinSeenAt[Slot] == 0)
			{
				default.JoinSeenAt[Slot] = Now;
			}
			if (Now - default.JoinSeenAt[Slot] < 10 && Now >= default.JoinSeenAt[Slot])
			{
				continue;
			}
		}
		default.JoinSeenAt[Slot] = 0;
		if (!bComesIn && (NewState == PS_LOADING || NewState == PS_CONNECTED))
		{
			default.PlayerStates[Slot] = NewState;    // no toast for loading a map
			continue;
		}
		if (bComesIn)
		{
			if (OldState == PS_RECONNECTING || OldState == PS_LEFT)
			{
				if (!bWaitedFor)
				{
					Toast(DisplayName(Slot) @ "is back", Slot);
				}
			}
			else if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			{
				Toast("You joined" @ DisplayName(Slot) $ "'s campaign", Slot);
			}
			else if (default.PlayerNames[Slot] == "")
			{
				Toast("A new player joined the campaign", Slot);
			}
			else
			{
				Toast(DisplayName(Slot) @ "joined the campaign", Slot);
			}
		}
		else if (NewState == PS_RECONNECTING)
		{
			if (!bWaitedFor)
			{
				Toast(DisplayName(Slot) @ "is rejoining", Slot);
			}
		}
		else if (NewState == PS_LEFT && OldState != PS_NONE && !bWaitedFor)
		{
			Toast(DisplayName(Slot) @ "left the campaign", Slot);
		}
		default.PlayerStates[Slot] = NewState;
	}
	default.PlayerStates[MySlot()] = PS_CONNECTED;
}

static function SetName(int Slot, string PlayerText, bool bLog)
{
	if (Slot < 0 || Slot >= MAX_PLAYERS || PlayerText == "" || default.PlayerNames[Slot] == PlayerText)
	{
		return;
	}
	default.PlayerNames[Slot] = PlayerText;
	// the Join co-op screen names the hosts a guest joined; the Load screen names the players of a co-op campaign
	if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST && GuestSide())
	{
		class'CoopGuestMemory'.static.HostNamed(PlayerText);
	}
	else if (Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST && !GuestSide())
	{
		class'CoopSaveTags'.static.NoteThisCampaign(PlayerText, Slot);
	}
	if (bLog)
	{
		`log("name of player" @ Slot $ ":" @ PlayerText,, 'CoopRoster');
	}
}

static function SendName(int Slot, string PlayerText)
{
	local array<byte> Params;

	if (PlayerText == "")
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(PlayerText, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopName", Params);
}

// "state:waited:name" per slot (waited: 1 while the mission waits for that player), joined with '|' (names cannot hold
// '|': it is replaced).
static function string Encode()
{
	local string S;
	local int Slot;

	for (Slot = 0; Slot < MAX_PLAYERS; Slot++)
	{
		S $= (Slot == 0 ? "" : "|") $ StateOf(Slot) $ ":" $ (Slot < default.WaitedFor.Length ? default.WaitedFor[Slot] : 0)
			$ ":" $ Repl(default.PlayerNames[Slot], "|", "/");
	}
	return S;
}

static function SendRoster()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Encode(), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopRoster", Params);
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local array<string> Entries;
	local array<int> NewStates, NewWaitedFor;
	local int Slot, Colon, Now;
	local string PlayerText, Rest;

	// Guest: a batch of a history arrived (CoopHistoryPacer marks every batch), so the host is sending: the join
	// watchdog (CoopLink.JoinNoHistorySeconds) counts from the newest batch, not from the slot. A transfer can take
	// longer than the watchdog's 150 s: lategame_size[64] 2026-11-28 sent 62 MB (105,524 pieces, about 600 a second);
	// a watchdog counting from the slot cut it at 76,800 pieces twice, and each new join sent the whole history again.
	if (Command == "CoopHistoryMark")
	{
		if (GuestSide() && class'CoopLink'.default.JoinedAt > 0)
		{
			class'CoopLink'.default.JoinedAt = class'CoopLink'.static.Now();
		}
		return;
	}
	if (Command == "CoopLoading" || Command == "CoopLoaded")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (!GuestSide() && Slot > 0 && Slot < MAX_PLAYERS)
		{
			if (!class'CoopRole'.static.LiveGuest(Slot))
			{
				`log("player" @ Slot $ "'s" @ Command @ "ignored: its connection is not live",, 'CoopRoster');
				return;
			}
			if (Command == "CoopLoading")
			{
				MarkLoading(Slot);
			}
			else
			{
				if (default.LoadingFlags.Length < MAX_PLAYERS)
				{
					default.LoadingFlags.Length = MAX_PLAYERS;
				}
				default.LoadingFlags[Slot] = 0;
				if (default.JoiningConnections > 0)
				{
					default.JoiningConnections--;
				}
			}
			`log("player" @ Slot @ (Command == "CoopLoading" ? "is loading a map" : "finished loading"),, 'CoopRoster');
		}
		return;
	}
	if (Command == "CoopName")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		PlayerText = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		// the name of a guest refused a moment ago goes into the refusal's toast only: kept, it would list the guest
		// in the player panel as a player who left, and the Load screen would name it among the campaign's players
		if (!GuestSide() && default.RefusedSlot > 0 && Slot == default.RefusedSlot)
		{
			default.RefusedSlot = 0;
			Now = class'CoopMissionLoading'.static.ClockSeconds();
			if (Now - default.RefusedAt <= RESEND_SECONDS && Now >= default.RefusedAt)
			{
				Toast(RefusalText(PlayerText, default.RefusedDiff));
				return;
			}
		}
		SetName(Slot, PlayerText, true);
		return;
	}
	if (Command != "CoopRoster" || !GuestSide())
	{
		return;
	}
	ParseStringIntoArray(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams), Entries, "|", false);
	NewStates.Length = MAX_PLAYERS;
	NewWaitedFor.Length = MAX_PLAYERS;
	for (Slot = 0; Slot < MAX_PLAYERS && Slot < Entries.Length; Slot++)
	{
		Colon = InStr(Entries[Slot], ":");
		if (Colon < 0)
		{
			continue;
		}
		NewStates[Slot] = int(Left(Entries[Slot], Colon));
		Rest = Mid(Entries[Slot], Colon + 1);
		Colon = InStr(Rest, ":");
		if (Colon < 0)
		{
			continue;
		}
		NewWaitedFor[Slot] = int(Left(Rest, Colon));
		SetName(Slot, Mid(Rest, Colon + 1), true);
	}
	Apply(NewStates, NewWaitedFor);
}

// Host: a guest is about to load the Avenger with the campaign just sent (CoopTacticalNet, "CoopEnterAvenger"), or it
// told us it loads a map ("CoopLoading"). The load's start is the first of the two.
static function MarkLoading(int Slot)
{
	if (Slot <= 0 || Slot >= MAX_PLAYERS)
	{
		return;
	}
	if (default.LoadingFlags.Length < MAX_PLAYERS)
	{
		default.LoadingFlags.Length = MAX_PLAYERS;
	}
	if (default.LoadingSince.Length < MAX_PLAYERS)
	{
		default.LoadingSince.Length = MAX_PLAYERS;
	}
	if (default.LoadingFlags[Slot] == 0)
	{
		default.LoadingSince[Slot] = class'CoopMissionLoading'.static.ClockSeconds();
	}
	default.LoadingFlags[Slot] = 1;
}

// Host: merges go to every connection, and a guest that has not got our history applies one to its old history
// (soak4 2026-11-27: the guest, back at the main menu after a mission, connected 0.3 s before a merge batch and
// 0.04 s before its campaign send, and logged a DESYNC). So a connection holds merges from the moment it is
// accepted, before its hello, until a guest reports a map loaded with our history ("CoopLoaded"). The engine
// accepts and notifies within one call, and batches go out from a timer, so no merge can reach a connection
// before this runs: the guest needs no rule of its own.
// Until it logs in, the connection itself holds merges (CoopRole.LoginsPending): it may be no player's, and one that
// never logs in leaves the list after CoopRole.LOGIN_SECONDS. A login counts here.
// Logins are counted, not tracked by index: the engine's indices shift when an earlier connection closes
// (a reconnecting guest: accepted 0, accepted 1, closed 0, ...), and commands carry no index. When a player's
// connection closes, the joining count can only shrink to the logins left; if a loaded guest's connection closes
// while another guest joins, the count stays one too high and the 60 s limit below releases the hold.
static function ServerOpened()
{
	Init();    // its connection delegates must see the first connection
	default.LiveConnections = 0;
	default.JoiningConnections = 0;
}

function OnAcceptedConnection(int ConnectionIdx)
{
	if (!GuestSide())
	{
		`log("connection" @ ConnectionIdx @ "accepted: merges wait until it logs in",, 'CoopRoster');
	}
}

function OnPlayerJoined(string RequestURL, string Address, const UniqueNetId UniqueId, bool bSupportsAuth)
{
	if (GuestSide())
	{
		return;
	}
	default.LiveConnections++;
	default.JoiningConnections++;
	default.HoldSince = 0;    // the 60 s limit counts from the newest join
	`log("a player logged in: merges wait until its guest has loaded our history (joining"
		@ default.JoiningConnections @ "of" @ default.LiveConnections $ ")",, 'CoopRoster');
}

function OnConnectionClosed(int ConnectionIdx)
{
	if (GuestSide() || class'CoopRole'.static.IsStranger(ConnectionIdx))
	{
		return;
	}
	class'CoopHistoryPacer'.static.ConnectionClosed();
	default.LiveConnections = Max(0, default.LiveConnections - 1);
	default.JoiningConnections = Min(default.JoiningConnections, default.LiveConnections);
}

// Host: a guest joins, waits for the campaign's ack, gets a history transfer or loads the Avenger.
static function bool GuestsJoining()
{
	local int Slot;

	if (class'CoopTacticalNet'.default.CampaignAckSlots.Length > 0 || default.JoiningConnections > 0
		|| class'CoopRole'.static.LoginsPending() > 0 || class'CoopHistoryPacer'.static.Active())
	{
		return true;
	}
	for (Slot = 1; Slot < default.LoadingFlags.Length; Slot++)
	{
		if (default.LoadingFlags[Slot] != 0 && class'CoopRole'.default.ConnectedSlots.Find(Slot) != INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}

// Host: hold merge batches (CoopSession.FlushBatch) from a guest's connection until it has loaded the Avenger with
// the campaign: while it joins, while the campaign waits for its ack, and while it loads the map; at most 60 s after
// the history transfer (CoopHistoryPacer) has ended. A merge sent while a transfer ran reached the guest amid the
// history's pieces, and the guest never applied that history (busyjoin 2026-11-28: a 20 MB join took 61 s, the merge
// went out at 60 s, the guest waited 150 s and reconnected). The transfer's length grows with the history.
static function bool HoldMerges()
{
	local int Slot, Now;

	if (GuestSide() || class'CoopSession'.static.InTactical())
	{
		default.HoldSince = 0;
		return false;
	}
	if (!GuestsJoining())
	{
		if (default.HoldSince != 0)
		{
			`log("merges: guests are on the Avenger, sending again",, 'CoopRoster');
		}
		default.HoldSince = 0;
		return false;
	}
	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (default.HoldSince == 0)
	{
		default.HoldSince = Now;
		`log("merges: held while a guest joins or loads the Avenger",, 'CoopRoster');
	}
	if (class'CoopHistoryPacer'.static.Active())
	{
		default.HoldSince = Now;
	}
	if (Now - default.HoldSince > 60 || Now < default.HoldSince)
	{
		`log("merges: held 60 s, sending anyway",, 'CoopRoster');
		default.HoldSince = 0;
		for (Slot = 1; Slot < default.LoadingFlags.Length; Slot++)
		{
			default.LoadingFlags[Slot] = 0;
		}
		default.JoiningConnections = 0;
		return false;
	}
	return true;
}

// Guest: about to load a map (bLoading) or done loading one, for the host's panel ("loading"). The load's start is also
// a heartbeat phase: the host does not take the loading game's silence for a crash (CoopHeartbeat). The map command
// that follows travels at the engine's next tick, after the network manager sent both.
static function GuestLoading(bool bLoading)
{
	local array<byte> Params;

	if (!GuestSide() || !class'CoopSession'.static.IsConnected())
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(MySlot(), Params);
	`XCOMNETMANAGER.SendRemoteCommand(bLoading ? "CoopLoading" : "CoopLoaded", Params);
	`log("told the host:" @ (bLoading ? "loading a map" : "map loaded"),, 'CoopRoster');
	class'CoopGuestLogLink'.static.MapLoaded(!bLoading);
	if (bLoading)
	{
		class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_LOADING);
	}
}
