//---------------------------------------------------------------------------------------
//  FILE:    CoopResync.uc
//  PURPOSE: Heals a desync on the Avenger: the host's whole campaign replaces the guests' copies, through the send and
//           the map load a join uses (CoopTacticalNet.HostSendCampaign, "CoopEnterAvenger", the mirror entry of
//           CoopHeadquartersGame). The host's campaign wins.
//           Triggers: a guest whose campaign differs from the host's after a merge (CoopSession, "DESYNC"), or whose
//           baton grant waited CoopSession.GrantResyncSeconds on a fingerprint or maxID mismatch, asks the host
//           ("CoopResyncRequest"). The host starts one itself on the same two mismatches on its side (a guest held
//           the baton).
//           Flow: host "CoopResyncStart" -> every guest drops the baton if it holds it, together with its frames not
//                 sent yet, and answers "CoopResyncReady" behind the batches it sent -> the host takes the baton,
//                 unless its grant to a guest is in flight (that guest takes it once it has the new campaign) ->
//                 "CoopResyncFp" (fingerprint of the history sent) and the campaign -> each guest acknowledges it,
//                 loads the Avenger with it and compares fingerprints ("resync done: in sync").
//           Once the host holds the baton ("CoopResyncFp" flag 1), a guest drops a grant still pending and a baton it
//           took meanwhile (CoopSession.HostTookBaton), so one copy holds it.
//           A resync that ends with no guest's result (they left, or a mission began) does not count (Tick).
//           3-4 players: the engine hands every queued history piece to every connection (XCom2.exe TickOutData
//           +0xe05fa0, SendData +0xe00f10: PendingGameData.ConnectionIndex is never read), and ReceiveHistory replaces
//           the live history before any script runs. So every guest gets the campaign and reloads the Avenger, as for
//           a join.
//           A resync that leaves the copies apart asks again; after MaxAttempts in a row without "in sync" both sides
//           stop ("resync gave up"), and the guest's game says so in the game's dialog, with a Rejoin choice: a rejoin
//           loads the host's campaign through a fresh join (OfferRejoin). Inside a mission nothing happens: the strategy batches are off there, and every
//           guest gets the campaign whole after the mission.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopResync extends Object config(CoopCampaign);

const MaxAttempts = 2;     // resyncs in a row without "in sync"
const ReadySeconds = 5;    // host: how long it waits for the guests' "CoopResyncReady"
const AskSeconds = 60;     // guest: a request the host did not take up may be made again after this

// runtime state (config only so the default may be written)
var config bool bInited;
var config int Attempts;           // resyncs asked for (guest) or sent (host) since the copies were last in sync
var config bool bGaveUp;           // Attempts reached MaxAttempts (logged once)
var config bool bRejoinOffered;    // guest: the dialog of the give-up was raised (once until the copies are in sync)
var config int Finished;           // resyncs loaded here (guest) or reported by a guest (host): the harness's @waitresync
// host
var config bool bStarting;         // "CoopResyncStart" sent, guests' answers missing
var config array<int> ReadySlots;  // guests whose "CoopResyncReady" is missing
var config int StartedAt;
var config bool bGrantOut;         // a guest waits on the host's baton grant: the grant stays in flight
var config bool bSendDue;          // the next campaign send is the resync's (Sending)
var config array<int> DoneSlots;   // guests the last resync went to, until one reports "CoopResyncDone"
// guest
var config bool bAsked;            // "CoopResyncRequest" sent, no resync history announced yet
var config int AskedAt;
var config bool bLoading;          // a resync history is coming or loading; compared once the Avenger is up
var config string HostFp;          // fingerprint of the history the host sent
var config bool bHostTookBaton;    // the host holds the baton after the resync

static function Init()
{
	local CoopResync Resync;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Resync = new class'CoopResync';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Resync.OnRemoteCommand);
}

// Wall-clock seconds since Then (CoopMissionLoading.ClockSeconds): a map load restarts the world's clocks. Then == 0
// is a time that never happened (CoopDropWait.Since).
static function int SecondsSince(int Then)
{
	local int Seconds;

	if (Then == 0)
	{
		return class'CoopDropWait'.const.NEVER_SECONDS;
	}
	Seconds = class'CoopMissionLoading'.static.ClockSeconds() - Then;
	return Seconds < 0 ? Seconds + 86400 : Seconds;    // past midnight
}

// CoopSession: this copy's campaign differs from the partner's.
static function Mismatch(string Why)
{
	if (class'CoopSession'.static.InTactical() || !class'CoopSession'.static.IsConnected())
	{
		return;
	}
	if (class'CoopRole'.static.IsGuest())
	{
		Ask(Why);
		return;
	}
	`log("resync requested:" @ Why,, 'CoopCampaign');
	Start();
}

// CoopSession: a merge left both copies with the same fingerprint.
static function InSync()
{
	if (default.Attempts > 0 || default.bGaveUp)
	{
		`log("resync: the copies are in sync again",, 'CoopCampaign');
	}
	default.Attempts = 0;
	default.bGaveUp = false;
	default.bRejoinOffered = false;
}

static function GiveUp(string Why)
{
	if (!default.bGaveUp)
	{
		`log("resync gave up:" @ MaxAttempts @ "resyncs in a row left the copies apart" $ (Why != "" ? "; last mismatch:" @ Why : ""),, 'CoopCampaign');
	}
	default.bGaveUp = true;
	if (class'CoopRole'.static.IsGuest())
	{
		OfferRejoin();
	}
}

// Guest: the game's dialog says that the campaigns still differ, and offers a rejoin. A dialog raised before the map is
// up and settled would go with it: a later mismatch offers it again.
static function OfferRejoin()
{
	local XComPresentationLayerBase Pres;
	local TDialogueBoxData Data;
	local CoopResync Resync;
	local string Host;

	Pres = `PRESBASE;
	if (default.bRejoinOffered || Pres == none || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited
		|| !Pres.IsPresentationLayerReady() || !class'CoopMissionLoading'.static.MapSettled())
	{
		return;
	}
	default.bRejoinOffered = true;
	Host = class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Resync = new class'CoopResync';
	Data.eType = eDialog_Warning;
	Data.strTitle = "Your campaign differs from" @ Host $ "'s";
	Data.strText = "Two copies of" @ Host $ "'s campaign did not make yours match, so what you see may differ from what"
		@ Host @ "sees. Rejoin to load" @ Host $ "'s campaign again.";
	Data.strAccept = "Rejoin";
	Data.strCancel = "Keep playing";
	Data.fnCallback = Resync.OnRejoinAnswer;
	Pres.UIRaiseDialog(Data);
	`log("resync: offered a rejoin",, 'CoopCampaign');
}

function OnRejoinAnswer(name Action)
{
	RejoinAnswer(Action == 'eUIAction_Accept');
}

// The player's answer. A rejoin leaves the connection as this game's own drop does, and the reconnect behind the
// loading screen takes the host's campaign as a join does.
static function RejoinAnswer(bool bRejoin)
{
	`log("resync: rejoin" @ (bRejoin ? "chosen" : "declined"),, 'CoopCampaign');
	if (bRejoin)
	{
		class'CoopLink'.static.DropHost(class'CoopMissionLoading'.const.LEFT_REJOIN, "Your campaign differed from"
			@ class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) $ "'s");
	}
}

// ---------------------------------------------------------------- guest

static function Ask(string Why)
{
	local array<byte> Params;

	if (default.bLoading || (default.bAsked && SecondsSince(default.AskedAt) < AskSeconds))
	{
		return;    // one at a time
	}
	if (default.Attempts >= MaxAttempts)
	{
		GiveUp(Why);
		return;
	}
	default.Attempts++;
	default.bAsked = true;
	default.AskedAt = class'CoopMissionLoading'.static.ClockSeconds();
	`log("resync requested:" @ Why,, 'CoopCampaign');
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Why, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopResyncRequest", Params);
}

// CoopHUDScreen, guest: the map it loaded is up. After a resync, the campaign just loaded is the host's: compare it.
// A baton grant that waited on the mismatch is checked again here (its retry timer died with the old map).
static function GuestLoaded()
{
	local CoopSession Session;
	local array<byte> Params;
	local string Fp;
	local bool bMatch;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	default.bAsked = false;
	if (default.bLoading)
	{
		default.bLoading = false;
		default.Finished++;
		Fp = class'CoopSession'.static.Fingerprint();
		bMatch = Fp == default.HostFp;
		if (bMatch)
		{
			`log("resync done: in sync fp=" $ Fp,, 'CoopCampaign');
			class'CoopRoster'.static.Toast("In sync with the host again");
			default.Attempts = 0;
			default.bGaveUp = false;
			default.bRejoinOffered = false;
			// The host has not held the baton since its grant, so the campaign just loaded holds every frame the grant
			// waited for, whatever fingerprint the grant named.
			if (class'CoopSession'.default.bGrantPending && !default.bHostTookBaton)
			{
				class'CoopSession'.default.GrantFp = Fp;
				class'CoopSession'.default.GrantMaxID = class'CoopSession'.static.MaxObjectID();
				`log("resync: the pending baton grant now names the resynced campaign",, 'CoopCampaign');
			}
		}
		else
		{
			`log("resync done: still out of sync local=" $ Fp @ "host=" $ default.HostFp,, 'CoopCampaign');
		}
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bMatch ? 1 : 0, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopResyncDone", Params);
		if (!bMatch)
		{
			Ask("still out of sync after the resync: local=" $ Fp @ "host=" $ default.HostFp);
		}
	}
	if (class'CoopSession'.default.bGrantPending)
	{
		// the history just loaded is the newest remote change (TryAcceptGrant's quiet period; the old map's clock is gone)
		class'CoopSession'.default.LastRemoteFrameTime = class'CoopSession'.static.Now();
		Session = new class'CoopSession';
		Session.TryAcceptGrant();
	}
}

// CoopSession, guest: the connection to the host closed; a resync under way is gone with it.
static function HostLost()
{
	default.bAsked = false;
	default.bLoading = false;
}

// Guest, "CoopResyncStart": the host's campaign replaces this copy, so this copy changes nothing more. Batches already
// sent reach the host before the answer (one ordered channel); frames not sent yet are dropped.
static function Release()
{
	local array<byte> Params;

	if (class'CoopSession'.default.bHasBaton)
	{
		class'CoopSession'.static.DropBaton();
		`log("resync: the baton goes to the host; frames not sent yet are dropped",, 'CoopCampaign');
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopSession'.default.bGrantPending ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopResyncReady", Params);
	`log("resync: ready for the host's campaign, baton grant waiting=" $ class'CoopHarness'.static.BoolStr(class'CoopSession'.default.bGrantPending),, 'CoopCampaign');
}

// ---------------------------------------------------------------- host

static function Start()
{
	local array<byte> Params;
	local string Names;
	local int i;

	if (class'CoopSession'.static.InTactical() || class'CoopLink'.default.bReopenPending || class'CoopLink'.default.bReturnPending
		|| class'CoopLink'.default.bReopenAfterReturn || class'CoopLink'.default.bCampaignWait)
	{
		`log("resync refused: a mission runs or ends; every guest gets the campaign whole after it",, 'CoopCampaign');
		return;
	}
	if (default.bStarting)
	{
		`log("resync: one is under way already",, 'CoopCampaign');
		return;
	}
	if (class'CoopTacticalNet'.default.CampaignAckSlots.Length > 0 || class'CoopLink'.default.bJoinSendPending
		|| class'CoopTacticalNet'.default.HeldSend != "")
	{
		`log("resync not needed: a campaign send to every guest is due or under way",, 'CoopCampaign');
		return;
	}
	if (default.Attempts >= MaxAttempts)
	{
		GiveUp("");
		return;
	}
	if (class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		return;
	}
	default.bStarting = true;
	default.ReadySlots = class'CoopRole'.default.ConnectedSlots;
	default.StartedAt = class'CoopMissionLoading'.static.ClockSeconds();
	default.bGrantOut = false;
	Params.Length = 0;    // the command carries no parameters
	`XCOMNETMANAGER.SendRemoteCommand("CoopResyncStart", Params);
	`log("resync started: waiting for guests" @ class'CoopLink'.static.SlotList(default.ReadySlots) @ "to release the baton",, 'CoopCampaign');
	// built with if/else: UCC mis-compiles nested string ternaries (CoopPlayersPanel.ShowRows)
	for (i = 0; i < default.ReadySlots.Length; i++)
	{
		if (i > 0 && i == default.ReadySlots.Length - 1)
		{
			Names $= " and ";
		}
		else if (i > 0)
		{
			Names $= ", ";
		}
		Names $= class'CoopRoster'.static.DisplayName(default.ReadySlots[i]);
	}
	class'CoopRoster'.static.Toast("Resending the campaign to" @ Names);
}

// CoopLink.Tick, host: the campaign goes out from here, not from inside the network callback of the last answer (a
// history sent from a receive callback reached only some connections, CoopTacticalNet.SendRelay). A guest that does
// not answer (it left, or is loading a map) is not waited for.
static function Tick()
{
	local int i;

	// a resync that ends without any guest's result (each guest it went to left, or a mission began during the
	// transfer) does not count towards MaxAttempts: only a result shows whether the copies still differ
	for (i = default.DoneSlots.Length - 1; i >= 0; i--)
	{
		if (class'CoopRole'.default.ConnectedSlots.Find(default.DoneSlots[i]) == INDEX_NONE)
		{
			default.DoneSlots.Remove(i, 1);
			if (default.DoneSlots.Length == 0)
			{
				EndedWithoutResult("every guest it went to left");
			}
		}
	}
	if (default.DoneSlots.Length > 0 && class'CoopSession'.static.InTactical())
	{
		default.DoneSlots.Length = 0;
		EndedWithoutResult("a mission began");
	}
	if (!default.bStarting)
	{
		return;
	}
	if (default.ReadySlots.Length == 0)
	{
		Send("every guest is ready");
	}
	else if (SecondsSince(default.StartedAt) >= ReadySeconds)
	{
		Send("no answer from players" @ class'CoopLink'.static.SlotList(default.ReadySlots) @ "after" @ ReadySeconds @ "s");
	}
}

static function EndedWithoutResult(string Why)
{
	default.Attempts = Max(default.Attempts - 1, 0);
	`log("resync ended without a result (" $ Why $ "); it does not count",, 'CoopCampaign');
}

static function Send(string Why)
{
	default.bStarting = false;
	default.ReadySlots.Length = 0;
	if (class'CoopSession'.static.InTactical() || class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		`log("resync dropped: no guest on the Avenger",, 'CoopCampaign');
		return;
	}
	`log("resync: sending the campaign (" $ Why $ ")",, 'CoopCampaign');
	TakeBaton();
	default.bSendDue = true;
	class'CoopTacticalNet'.static.HostSendCampaign();
}

// The host's campaign wins, so the host holds the baton for it, unless its own grant to a guest is in flight: that
// guest takes it once it has loaded the campaign.
static function TakeBaton()
{
	local array<byte> Params;

	if (class'CoopSession'.default.bHasBaton)
	{
		return;
	}
	if (class'CoopSession'.default.bGrantPending)
	{
		class'CoopSession'.default.bGrantPending = false;
		class'CoopSession'.static.SetBaton(true);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopSession'.default.BatonEpoch, Params);
		`XCOMNETMANAGER.SendRemoteCommand("CoopBatonAck", Params);
		`log("resync: the host takes the baton granted to it without waiting for the guest's frames",, 'CoopCampaign');
		return;
	}
	if (default.bGrantOut)
	{
		`log("resync: the host's baton grant stays in flight",, 'CoopCampaign');
		return;
	}
	class'CoopSession'.static.SetBaton(true);
	`log("resync: the host takes the baton",, 'CoopCampaign');
}

// CoopTacticalNet.HostSendCampaign, host: right before the campaign goes out. The fingerprint of the history sent goes
// ahead of it on the same ordered channel.
static function Sending()
{
	local array<byte> Params;
	local string Fp;

	if (!default.bSendDue)
	{
		return;
	}
	default.bSendDue = false;
	default.Attempts++;
	default.DoneSlots = class'CoopRole'.default.ConnectedSlots;
	Fp = class'CoopSession'.static.Fingerprint();
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Fp, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopSession'.default.bHasBaton ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopResyncFp", Params);
	`log("resync sent fp=" $ Fp @ "attempt" @ default.Attempts @ "of" @ MaxAttempts,, 'CoopCampaign');
}

// ---------------------------------------------------------------- commands

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, Flag;
	local string Text;

	if (Command == "CoopResyncRequest")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Text = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		if (!class'CoopRole'.static.IsGuest())
		{
			if (!class'CoopRole'.static.LiveGuest(Slot))
			{
				`log("resync request from player" @ Slot @ "ignored: its connection is not live",, 'CoopCampaign');
				return;
			}
			`log("resync request from player" @ Slot $ ":" @ Text,, 'CoopCampaign');
			Start();
		}
	}
	else if (Command == "CoopResyncStart")
	{
		if (class'CoopRole'.static.IsGuest() && !class'CoopSession'.static.InTactical())
		{
			class'CoopRoster'.static.Toast(default.bAsked ? "Out of sync: loading the host's campaign"
				: "Resyncing: loading the host's campaign");
			Release();
		}
	}
	else if (Command == "CoopResyncReady")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Flag = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsGuest() || !default.bStarting)
		{
			return;
		}
		if (Flag != 0)
		{
			default.bGrantOut = true;
		}
		default.ReadySlots.RemoveItem(Slot);
	}
	else if (Command == "CoopResyncFp")
	{
		Text = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Flag = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (!class'CoopRole'.static.IsGuest() || class'CoopSession'.static.InTactical())
		{
			return;
		}
		default.HostFp = Text;
		default.bHostTookBaton = Flag != 0;
		default.bLoading = true;
		default.bAsked = false;
		if (default.bHostTookBaton)
		{
			class'CoopSession'.static.HostTookBaton("the host holds the baton for the resynced campaign");
		}
		`log("resync: the host's campaign is coming, fp=" $ Text,, 'CoopCampaign');
	}
	else if (Command == "CoopResyncDone")
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Flag = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsGuest())
		{
			return;
		}
		`log("resync: player" @ Slot @ (Flag != 0 ? "is in sync" : "is still out of sync"),, 'CoopCampaign');
		default.Finished++;
		default.DoneSlots.Length = 0;
		if (Flag != 0)
		{
			default.Attempts = 0;
			default.bGaveUp = false;
			default.bRejoinOffered = false;
		}
	}
}
