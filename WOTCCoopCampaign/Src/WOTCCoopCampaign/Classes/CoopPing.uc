//---------------------------------------------------------------------------------------
//  FILE:    CoopPing.uc
//  PURPOSE: Map pings in missions: "CoopMapPing"(slot, x, y, z) marks a spot for every player for PING_SECONDS: a
//           label with the player's name in the player's colour, a marker on the tile, an arrow at the screen's edge while the tile is off
//           screen and a short sound (CoopPingMark). Sent from CoopTacticalController's console command CoopPing
//           (bindable to a key) at the 3D cursor. With 3-4 players the host forwards a guest's ping to the other
//           guests (guests connect only to the host).
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopPing extends Object config(CoopCampaign);

var config bool bInited;   // config only so the default may be written
var config int PingCount;  // numbers each shown ping: every ping is its own world message

const PING_SECONDS = 6.0;

static function Init()
{
	local CoopPing Ping;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Ping = new class'CoopPing';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Ping.OnRemoteCommand);
}

static function SendPing(vector Location)
{
	Init();
	Send(class'CoopRole'.static.LocalSlot(), Location);
	Show(class'CoopRole'.static.LocalSlot(), Location);    // the sender sees its own mark too
}

static function Send(int Slot, vector Location)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(int(Location.X), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(int(Location.Y), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(int(Location.Z), Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopMapPing", Params);
}

static function Show(int Slot, vector Location)
{
	local XComPlayerController PC;
	local string Text;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Text = class'CoopRoster'.static.ShortName(Slot);
	if (PC == none || XComPresentationLayer(PC.Pres) == none)
	{
		`log("ping from player" @ Slot @ "(" $ Text $ ") at" @ Location @ "dropped: no mission on this screen",, 'CoopPing');
		return;
	}
	default.PingCount++;
	`log("ping from player" @ Slot @ "(" $ Text $ ") at" @ Location,, 'CoopPing');
	class'CoopPingMark'.static.Show(Slot, "CoopPing" $ Slot $ "_" $ default.PingCount, Text, Location);
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local vector Location;
	local int Slot;

	if (Command != "CoopMapPing")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Location.X = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Location.Y = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Location.Z = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return;     // this guest's own ping, forwarded back by the host: shown when it was sent
	}
	Show(Slot, Location);
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(Slot, Location);   // forward to the other guests
	}
}
