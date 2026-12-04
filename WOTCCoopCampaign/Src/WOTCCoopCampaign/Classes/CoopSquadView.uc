//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadView.uc
//  PURPOSE: Guests watch the host pick the squad. Squad Select stays the host's screen (the mission launch is built
//           around the host); while it is open the host sends, every 2 s and on each change, the soldiers in the squad
//           with their owners, left to right as the host's screen shows them ("CoopSquadView"). CoopSquadPanel shows it on the guests' Avenger as a panel until the host leaves Squad
//           Select. The command also names what the host's Squad Select is, so that a guest knows whether it can open a
//           Squad Select of its own like it (CoopGuestSquadSelect): a mod that replaces the game's screen or draws its own
//           list (robojumper's Squad Select) leaves the guest the panel and its Loadout buttons (Replaced).
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopSquadView extends Object config(CoopCampaign);

const RESEND_SECONDS = 2;
const STALE_SECONDS = 6;
const NO_SOLDIERS = "No soldiers yet";    // the line of a squad with nobody in it: the view stays up

var config bool bInited;
var config string LastSent;
var config int SentAt;
var config string Received;     // "line|line..." from the host: one line per soldier
var config string ReceivedKind; // what the host's Squad Select is: "" for the game's own, else why a guest cannot copy it
var config int ReceivedAt;
var config string LastKind;
var config string TestKind;            // harness (CoopGuestViewSteps): what to say the host's Squad Select is, instead of what it is

static function Init()
{
	local CoopSquadView Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopSquadView';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// CoopLink.Tick, every second: the host in Squad Select sends the squad.
static function HostTick()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local UISquadSelect SquadSelect;
	local array<byte> Params;
	local array<int> Order;
	local string S, Owner, Kind;
	local int i, Slot, Now;
	local bool bAny;

	if (!class'CoopRole'.static.IsHost() || !class'CoopSession'.static.IsConnected() || `HQPRES == none
		|| `HQPRES.ScreenStack == none)
	{
		return;
	}
	SquadSelect = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (SquadSelect == none)
	{
		return;
	}
	Init();
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	if (XComHQ == none)
	{
		return;
	}
	Order = class'UIScreenListener_CoopSquadAssign'.static.ShownOrder(SquadSelect, XComHQ.Squad.Length);
	for (i = 0; i < Order.Length; i++)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[Order[i]].ObjectID));
		if (Unit == none)
		{
			continue;
		}
		Slot = class'CoopOwnership'.static.OwnerOf(Unit);
		Owner = "";
		if (Slot >= 0)
		{
			Owner = "  <font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'>"
				$ Repl(class'CoopRoster'.static.DisplayName(Slot), "|", "/") $ "</font>";
		}
		S $= (bAny ? "|" : "") $ Repl(Unit.GetName(eNameType_RankFull), "|", "/") $ Owner;
		bAny = true;
	}
	if (!bAny)
	{
		S = NO_SOLDIERS;
	}
	Kind = default.TestKind != "" ? default.TestKind : KindOf(SquadSelect.Class, SquadSelect.m_kSlotList != none && SquadSelect.m_kSlotList.bIsVisible);
	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (S == default.LastSent && Kind == default.LastKind && Now - default.SentAt < RESEND_SECONDS && Now >= default.SentAt)
	{
		return;
	}
	if (S != default.LastSent || Kind != default.LastKind)
	{
		`log("squad view sent:" @ Repl(S, "|", " / ") @ "kind=" $ Kind,, 'CoopSquad');
	}
	default.LastSent = S;
	default.LastKind = Kind;
	default.SentAt = Now;
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Kind, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadView", Params);
}

// What a host's Squad Select is, as the guest reads it: "" when it is the game's own screen with its slot list on screen,
// the screen's class name when a mod replaced the class, "list hidden" when a mod hides the game's list and draws its
// own (robojumper's Squad Select). A guest's own Squad Select is the game's and would show the soldiers differently.
static function string KindOf(class<UIScreen> ScreenClass, bool bListVisible)
{
	if (ScreenClass != class'UISquadSelect')
	{
		return string(ScreenClass.Name);
	}
	return bListVisible ? "" : "list hidden";
}

// Guest: the host's Squad Select is not the game's own, so a Squad Select of the guest's would not match it
static function bool Replaced()
{
	return Current() != "" && default.ReceivedKind != "";
}

// The squad the host is picking, or "" when the host is not in Squad Select (nothing for 6 s).
static function string Current()
{
	local int Age;

	if (default.Received == "")
	{
		return "";
	}
	Age = class'CoopMissionLoading'.static.ClockSeconds() - default.ReceivedAt;
	if (Age < 0 || Age > STALE_SECONDS)
	{
		return "";
	}
	return default.Received;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local string S, Kind;

	if (Command != "CoopSquadView")
	{
		return;
	}
	S = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	if (S != default.Received || Kind != default.ReceivedKind)
	{
		`log("squad view received:" @ Repl(S, "|", " / ") @ "kind=" $ Kind,, 'CoopSquad');
	}
	default.Received = S;
	default.ReceivedKind = Kind;
	default.ReceivedAt = class'CoopMissionLoading'.static.ClockSeconds();
}
