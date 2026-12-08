//---------------------------------------------------------------------------------------
//  FILE:    CoopKeptOrder.uc
//  PURPOSE: Shared turns (CoopSharedTurn): the action a player confirmed without the token (a kept action, an order),
//           drawn on the map where the player gave it, on every machine, until it goes out, is dropped or is
//           cancelled. The marks are the game's cursor marks in the player's colour (CoopKeptOrderView): the ribbon of
//           a move and the move puck where it ends; the "targeted" disc under an aimed object with a ring under the
//           soldier; the move puck on an aimed spot (a grenade's) with a ring under the soldier; a ring under a soldier
//           whose ability needs no target (Overwatch).
//           The machine whose player keeps an order sends it as "CoopKeptOrder"(slot,
//           "unit,ux,uy,uz,target,tx,ty,tz,sx,sy,sz,path") and "CoopKeptOrder"(slot, "-") once it ends. The tiles are
//           where the soldier and the target stand in the sender's history (the watcher's own model may lag), the spot
//           is where a move ends or the aimed spot, and the path is the move's corners as the game pulled them
//           ("x:y:z;...", CoopPresence.EncodePath; "+" for a move with too many corners: the puck still shows; "-" for
//           no move). The host passes both on to the other guests, ends the order of a guest whose connection closed,
//           and sends every order it knows to a guest that starts to watch the mission. Every machine forgets the
//           orders when the shared turn ends or a map starts.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopKeptOrder extends Object config(CoopCampaign);

const FIELDS = 12;

struct KeptMarks
{
	var bool bOn;           // an order is kept
	var int Unit;           // the soldier
	var TTile UnitTile;
	var int Target;         // the object aimed at; 0 = none
	var TTile TargetTile;
	var vector Spot;        // where the move ends, or the spot aimed at; zero = none
	var string Path;        // the move's corners, "x:y:z;...", "+" (a move with too many corners) or "-" (no move)
	var int Serial;         // counts the changes of this player's order: the view draws again when it changes
};

var config bool bInited;
var config array<KeptMarks> Orders;     // by player slot

static function Init()
{
	local CoopKeptOrder Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopKeptOrder';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// The order of Slot's player (no bOn: none).
static function KeptMarks Of(int Slot)
{
	local KeptMarks Nothing;

	if (Slot < 0 || Slot >= default.Orders.Length)
	{
		return Nothing;
	}
	return default.Orders[Slot];
}

// Slot's player keeps Marks now (Marks.bOn false: no order any more). Only a change counts.
static function Set(int Slot, KeptMarks Marks)
{
	local KeptMarks Old;

	if (Slot < 0 || Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS)
	{
		return;
	}
	if (default.Orders.Length <= Slot)
	{
		default.Orders.Length = Slot + 1;
	}
	Old = default.Orders[Slot];
	if (!Old.bOn && !Marks.bOn)
	{
		return;
	}
	Marks.Serial = Old.Serial + 1;
	default.Orders[Slot] = Marks;
	class'CoopKeptOrderView'.static.Need();
}

// The marks of an order as its context holds it: the soldier, the object aimed at (not the soldier itself), the path of
// the soldier's move and its end, or the spot aimed at when there is no object.
static function KeptMarks FromContext(XComGameStateContext_Ability Context)
{
	local KeptMarks Marks;
	local XComGameState_BaseObject Aimed;
	local XComGameState_Unit Unit;
	local PathingInputData Path;
	local array<vector> Points;
	local int i;

	Marks.bOn = true;
	Marks.Unit = Context.InputContext.SourceObject.ObjectID;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Marks.Unit));
	if (Unit != none)
	{
		Marks.UnitTile = Unit.TileLocation;
	}
	if (Context.InputContext.PrimaryTarget.ObjectID > 0 && Context.InputContext.PrimaryTarget.ObjectID != Marks.Unit)
	{
		Aimed = `XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.PrimaryTarget.ObjectID);
		if (X2GameRulesetVisibilityInterface(Aimed) != none)
		{
			Marks.Target = Aimed.ObjectID;
			X2GameRulesetVisibilityInterface(Aimed).GetKeystoneVisibilityLocation(Marks.TargetTile);
		}
	}
	Marks.Path = "-";
	foreach Context.InputContext.MovementPaths(Path)
	{
		if (Path.MovingUnitRef.ObjectID != Marks.Unit || Path.MovementData.Length < 2)
		{
			continue;
		}
		for (i = 0; i < Path.MovementData.Length; i++)
		{
			Points.AddItem(Path.MovementData[i].Position);
		}
		Marks.Path = class'CoopPresence'.static.EncodePath(Points);
		if (Marks.Path == "-")
		{
			Marks.Path = "+";
		}
		Marks.Spot = Points[Points.Length - 1];
		break;
	}
	if (Points.Length == 0 && Marks.Target == 0 && Context.InputContext.TargetLocations.Length > 0)
	{
		Marks.Spot = Context.InputContext.TargetLocations[0];
	}
	return Marks;
}

static function string Encode(KeptMarks Marks)
{
	if (!Marks.bOn)
	{
		return "-";
	}
	return Marks.Unit $ "," $ Marks.UnitTile.X $ "," $ Marks.UnitTile.Y $ "," $ Marks.UnitTile.Z $ "," $ Marks.Target $ ","
		$ Marks.TargetTile.X $ "," $ Marks.TargetTile.Y $ "," $ Marks.TargetTile.Z $ "," $ int(Marks.Spot.X) $ ","
		$ int(Marks.Spot.Y) $ "," $ int(Marks.Spot.Z) $ "," $ Marks.Path;
}

// An order as Encode wrote it; "-" or a short line is no order.
static function KeptMarks Decode(string Encoded)
{
	local KeptMarks Marks;
	local array<string> Parts;

	ParseStringIntoArray(Encoded, Parts, ",", false);
	if (Parts.Length < FIELDS)
	{
		return Marks;
	}
	Marks.bOn = true;
	Marks.Unit = int(Parts[0]);
	Marks.UnitTile.X = int(Parts[1]);
	Marks.UnitTile.Y = int(Parts[2]);
	Marks.UnitTile.Z = int(Parts[3]);
	Marks.Target = int(Parts[4]);
	Marks.TargetTile.X = int(Parts[5]);
	Marks.TargetTile.Y = int(Parts[6]);
	Marks.TargetTile.Z = int(Parts[7]);
	Marks.Spot.X = float(Parts[8]);
	Marks.Spot.Y = float(Parts[9]);
	Marks.Spot.Z = float(Parts[10]);
	Marks.Path = Parts[11];
	return Marks;
}

// What an order is, for the logs: "move", "aim", "spot" or "self" (its ability needs no target); "move+aim" for a move
// that ends in an attack.
static function string Kind(KeptMarks Marks)
{
	if (!Marks.bOn)
	{
		return "off";
	}
	if (Marks.Path != "-")
	{
		return Marks.Target > 0 ? "move+aim" : "move";
	}
	if (Marks.Target > 0)
	{
		return "aim";
	}
	return IsZero(Marks.Spot) ? "self" : "spot";
}

// This machine's player keeps the action of Context: its marks show here and go to the other machines.
static function Keep(XComGameStateContext_Ability Context)
{
	local KeptMarks Marks;
	local int Me;

	Me = class'CoopRole'.static.LocalSlot();
	Marks = FromContext(Context);
	Set(Me, Marks);
	`log("kept order of player" @ Me $ ":" @ Kind(Marks) @ "unit" @ Marks.Unit @ "target" @ Marks.Target @ "path"
		@ class'CoopPresence'.static.ParsePath(Marks.Path).Length @ "points",, 'CoopShared');
	Send(Me, Encode(Marks));
}

// This machine's kept action ended (Why: it goes out, it was dropped, cancelled): its marks go here and on the others.
static function End(string Why)
{
	local KeptMarks Nothing;
	local int Me;

	Me = class'CoopRole'.static.LocalSlot();
	if (!Of(Me).bOn)
	{
		return;
	}
	Set(Me, Nothing);
	`log("kept order of player" @ Me @ "ends:" @ Why,, 'CoopShared');
	Send(Me, "-");
}

// Every order on this machine ends (the shared turn ended, a map starts): the machines that kept them end them too.
static function ForgetAll(string Why)
{
	local KeptMarks Nothing;
	local int Slot, Count;

	for (Slot = 0; Slot < default.Orders.Length; Slot++)
	{
		if (default.Orders[Slot].bOn)
		{
			Set(Slot, Nothing);
			Count++;
		}
	}
	if (Count > 0)
	{
		`log("kept orders forgotten:" @ Count @ "(" $ Why $ ")",, 'CoopShared');
	}
}

// Host: the connection of Slot's player closed. Its order ends here and on the other guests.
static function PlayerGone(int Slot)
{
	local KeptMarks Nothing;

	if (!Of(Slot).bOn)
	{
		return;
	}
	Set(Slot, Nothing);
	`log("kept order of player" @ Slot @ "ends: its connection closed",, 'CoopShared');
	Send(Slot, "-");
}

// Host: a guest starts to watch the mission; it hears of every order kept now.
static function SendKnown()
{
	local int Slot;

	for (Slot = 0; Slot < default.Orders.Length; Slot++)
	{
		if (default.Orders[Slot].bOn)
		{
			Send(Slot, Encode(default.Orders[Slot]));
		}
	}
}

static function Send(int Slot, string Encoded)
{
	local array<byte> Params;

	if (!`XCOMNETMANAGER.HasConnections() && !class'CoopLedger'.static.Sequenced())
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Encoded, Params);
	class'CoopLedger'.static.Send("CoopKeptOrder", Params);
}

// "CoopKeptOrder"(slot, order) from another machine: that player's order as it is now. The host passes it on.
static function Receive(int Slot, string Encoded)
{
	local KeptMarks Marks;

	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return;
	}
	if (class'CoopRole'.static.IsHost() && !class'CoopRole'.static.LiveGuest(Slot))
	{
		`log("kept order of player" @ Slot @ "ignored: its connection is not live",, 'CoopShared');
		return;
	}
	if (class'CoopRole'.static.IsHost() && !class'CoopLedger'.static.Fresh(Slot, "CoopKeptOrder"))
	{
		return;
	}
	Marks = Decode(Encoded);
	`log("kept order of player" @ Slot $ ":" @ Kind(Marks) @ "unit" @ Marks.Unit @ "target" @ Marks.Target,, 'CoopShared');
	Set(Slot, Marks);
	if (class'CoopRole'.static.IsHost() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(Slot, Encoded);
	}
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot;

	if (Command != "CoopKeptOrder")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Receive(Slot, class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams));
}
