//---------------------------------------------------------------------------------------
//  FILE:    CoopKeptOrderView.uc
//  PURPOSE: The kept orders of every player (CoopKeptOrder) on this machine's map, this machine's own included, in each
//           player's colour, with the game's cursor meshes (CoopPresenceRing) and its ribbon (CoopPresencePath):
//             - a move: the ribbon along the path and the move puck where it ends;
//             - an aim at an object: the "targeted" disc under it and a ring under the soldier;
//             - an aim at a spot: the move puck on the spot and a ring under the soldier;
//             - an ability with no target: a ring under the soldier.
//           One local Actor per mission map, made when an order first changes there (Need). It draws a player's marks
//           again when that player's order changes, and logs each change ("kept marks: ...") for the lab tests. The
//           marks stand where the order's sender saw the soldier and the target. Nothing here writes a game state.
//---------------------------------------------------------------------------------------
class CoopKeptOrderView extends Actor;

struct OrderMarks
{
	var CoopPresenceRing UnitRing;      // under the soldier of an order that is not a move
	var CoopPresenceRing TargetRing;    // the "targeted" disc under the object aimed at
	var CoopPresenceRing SpotRing;      // the move puck where a move ends, or on the spot aimed at
	var CoopPresencePath PathLine;      // the move's ribbon
	var int SeenSerial;                 // the serial of the order the marks show (CoopKeptOrder.KeptMarks)
	var string Logged;
};
var array<OrderMarks> Sets;             // by player slot

// A kept order changed: on a mission map, the view that draws the orders exists.
static function Need()
{
	local CoopKeptOrderView View;
	local WorldInfo World;

	if (!class'CoopSession'.static.InTactical())
	{
		return;
	}
	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'CoopKeptOrderView', View)
	{
		return;
	}
	World.Spawn(class'CoopKeptOrderView');
}

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	Sets.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
}

event Tick(float DeltaTime)
{
	local CoopKeptOrder.KeptMarks Marks;
	local int Slot;

	for (Slot = 0; Slot < Sets.Length; Slot++)
	{
		Marks = class'CoopKeptOrder'.static.Of(Slot);
		if (Marks.Serial != Sets[Slot].SeenSerial)
		{
			Sets[Slot].SeenSerial = Marks.Serial;
			Draw(Slot, Marks);
		}
	}
}

// The marks of Slot's player as its order (Marks) says; none for no order.
function Draw(int Slot, CoopKeptOrder.KeptMarks Marks)
{
	local array<vector> Points;
	local string Line;
	local bool bMove;

	if (Sets[Slot].UnitRing == none)
	{
		Sets[Slot].UnitRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_UNIT);
		Sets[Slot].TargetRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_TARGET);
		Sets[Slot].SpotRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_CURSOR);
		Sets[Slot].PathLine = Spawn(class'CoopPresencePath');
	}
	bMove = Marks.bOn && Marks.Path != "-";
	if (bMove)
	{
		Points = class'CoopPresence'.static.ParsePath(Marks.Path);
	}
	if (Points.Length >= 2)
	{
		Sets[Slot].PathLine.Show(Points, Slot);
	}
	else
	{
		Sets[Slot].PathLine.Remove();
	}
	if (Marks.bOn && !bMove && Marks.Unit > 0)
	{
		Sets[Slot].UnitRing.Place(TileSpot(Marks.UnitTile), Slot, 1.0);
	}
	else
	{
		Sets[Slot].UnitRing.Remove();
	}
	if (Marks.bOn && Marks.Target > 0)
	{
		Sets[Slot].TargetRing.Place(TileSpot(Marks.TargetTile), Slot, 1.0);
	}
	else
	{
		Sets[Slot].TargetRing.Remove();
	}
	if (Marks.bOn && Marks.Target == 0 && !IsZero(Marks.Spot))
	{
		Sets[Slot].SpotRing.Place(class'CoopPresenceRing'.static.FloorSpot(Marks.Spot), Slot, 1.0);
	}
	else
	{
		Sets[Slot].SpotRing.Remove();
	}
	Line = class'CoopRoster'.static.ShortName(Slot) @ class'CoopKeptOrder'.static.Kind(Marks);
	if (Marks.bOn)
	{
		Line @= "unit" @ Marks.Unit @ "target" @ Marks.Target @ "path" @ Points.Length;
	}
	if (Line != Sets[Slot].Logged && (Marks.bOn || Sets[Slot].Logged != ""))
	{
		Sets[Slot].Logged = Marks.bOn ? Line : "";
		`log("kept marks:" @ Line,, 'CoopShared');
	}
}

static function vector TileSpot(TTile Tile)
{
	return class'CoopPresenceRing'.static.FloorSpot(`XWORLD.GetPositionFromTileCoordinates(Tile));
}

// Test harness (@shot): each kept order's marks the renderer drew in the last 0.3 s, then each mark shown but not drawn,
// with its tile and whether this camera can see it: on screen (UIUtilities.IsOnScreen), and its line of sight from the
// camera clear or blocked by the map (FastTrace). The renderer draws no mesh off screen, and none the map hides from
// the camera; a ribbon whose bounds reach the screen counts as drawn. Run 20261208-004031-test_shared_turn-k6j_ude_
// drew the ribbon of Bob's kept move, not its puck; run 20261208-011159-test_shared_turn-kafm0fz1 logged the puck's
// tile off screen.
static function LogDrawn()
{
	local CoopKeptOrderView View;
	local string Parts;
	local int Slot;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'CoopKeptOrderView', View)
	{
		for (Slot = 0; Slot < View.Sets.Length; Slot++)
		{
			if (View.Sets[Slot].UnitRing == none)
			{
				continue;
			}
			Parts = (View.Sets[Slot].PathLine.Drawn() ? " path" : "") $ (View.Sets[Slot].SpotRing.Drawn() ? " puck" : "")
				$ (View.Sets[Slot].TargetRing.Drawn() ? " target" : "") $ (View.Sets[Slot].UnitRing.Drawn() ? " unit" : "");
			if (Parts != "")
			{
				`log("shot: drawn kept order on the map:" @ class'CoopRoster'.static.ShortName(Slot) $ Parts,, 'CoopContent');
			}
			LogUnseen(Slot, "puck", View.Sets[Slot].SpotRing);
			LogUnseen(Slot, "target", View.Sets[Slot].TargetRing);
			LogUnseen(Slot, "unit", View.Sets[Slot].UnitRing);
		}
	}
}

// LogDrawn: a mark shown that the renderer did not draw, and why this camera may not see it.
static function LogUnseen(int Slot, string Part, CoopPresenceRing Ring)
{
	local Vector2D Screen;
	local vector Eye;
	local string Why;

	if (!Ring.bShown || Ring.Drawn())
	{
		return;
	}
	Eye = `CAMERASTACK.GetCameraLocationAndOrientation().Location;
	Why = class'UIUtilities'.static.IsOnScreen(Ring.Location, Screen, 0, 0) ? "on screen" : "off screen";
	Why $= Ring.FastTrace(Ring.Location, Eye) ? ", the camera's sight clear" : ", the camera's sight blocked by the map";
	`log("shot: kept order mark not drawn:" @ class'CoopRoster'.static.ShortName(Slot) @ Part @ "at tile"
		@ class'CoopContentTests'.static.TileStr(`XWORLD.GetTileCoordinatesFromPosition(Ring.Location)) $ ":" @ Why,, 'CoopContent');
}

event Destroyed()
{
	local int Slot;

	for (Slot = 0; Slot < Sets.Length; Slot++)
	{
		if (Sets[Slot].UnitRing != none)
		{
			Sets[Slot].UnitRing.Destroy();
			Sets[Slot].TargetRing.Destroy();
			Sets[Slot].SpotRing.Destroy();
			Sets[Slot].PathLine.Destroy();
		}
	}
	super.Destroyed();
}

defaultproperties
{
	bHidden=true
}
