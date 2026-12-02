//---------------------------------------------------------------------------------------
//  FILE:    CoopLeaving.uc
//  PURPOSE: A player who leaves from the pause menu (Exit to Main Menu, Quit to Desktop) tells the others first:
//           "CoopLeaving"(slot, kind). UIScreenListener_CoopPauseMenu sends it when the player accepts the menu's
//           question, before the game closes the connection.
//           The host's Exit to Main Menu is often a reload (a lost squad, another save): its guests keep reconnecting
//           as for any closed connection, and their "the host left" screen says that the host went to the main menu
//           (CoopMissionLoading). The host's Quit to Desktop ends the session: each guest leaves the map, stops
//           reconnecting and reads "<name> ended the session" on the main menu (Tick).
//           A guest's exit of either kind ends that guest's session: in a mission the host plays its soldiers at
//           once (CoopDropWait.GuestLeft).
//           A crash or a lost network sends nothing: the waits for a dropped player apply.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopLeaving extends Object config(CoopCampaign);

const KIND_MENU = 1;    // Exit to Main Menu
const KIND_QUIT = 2;    // Quit to Desktop

var config bool bInited;    // config only so the default may be written
var config int HostKind;    // guest: what the host said before its connection closed (KIND_*; 0 = nothing)
var config string EndedBy;  // guest: the name of the host that quit, until the main menu has said so ("" = none)

static function Init()
{
	local CoopLeaving Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopLeaving';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// The pause menu: this player accepted Exit to Main Menu or Quit to Desktop. True when a connection carries the word.
static function bool Announce(int Kind)
{
	local array<byte> Params;

	if (!`XCOMNETMANAGER.HasConnections())
	{
		return false;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRoster'.static.MySlot(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopLeaving", Params);
	class'CoopHistoryPacer'.static.TakeOver();
	`log("told the others: this player leaves (" $ (Kind == KIND_QUIT ? "quit to the desktop" : "exit to the main menu") $ ")",, 'CoopLeaving');
	return true;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, Kind;

	if (Command != "CoopLeaving")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopRoster'.static.GuestSide())
	{
		class'CoopDropWait'.static.NoteLeaving(Slot);
	}
	else if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		default.HostKind = Kind;
		`log("the host leaves (" $ (Kind == KIND_QUIT ? "quit to the desktop" : "exit to the main menu") $ ")",, 'CoopLeaving');
	}
}

// CoopLink.GuestLostHost: what the host said before the connection closed, once.
static function int TakeHostKind()
{
	local int Kind;

	Kind = default.HostKind;
	default.HostKind = 0;
	return Kind;
}

// CoopLink.GuestLostHost: the host quit the game. The guest leaves the map; the main menu says why (Tick).
static function HostQuit()
{
	default.EndedBy = class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	class'CoopDebrief'.static.Forget();
	`log("the host quit the game: no reconnect",, 'CoopLeaving');
}

// CoopLink.Tick: once the main menu is up after the host quit, the dialog, and the end of this guest's session.
static function Tick()
{
	if (default.EndedBy == "" || XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none
		|| !class'CoopLink'.static.ShowDialog("Co-op session ended", default.EndedBy @ "ended the session."))
	{
		return;
	}
	`log("session ended dialog:" @ default.EndedBy @ "ended the session.",, 'CoopLeaving');
	default.EndedBy = "";
	class'CoopLink'.static.GuestStop("the host ended the session");
}
