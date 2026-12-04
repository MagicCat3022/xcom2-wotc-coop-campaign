//---------------------------------------------------------------------------------------
//  FILE:    CoopPresenceRing.uc
//  PURPOSE: One ring on the map for the player whose turn the watcher sees (CoopPresenceView): their cursor, their
//           selected soldier or the unit they aim at. A local Actor with one mesh of the game's 3D cursor set, as
//           CoopPingMark is one for a ping; nothing here writes a game state. The ring takes the player's colour: the
//           mesh's material gets a child instance whose 'Color' parameter is set (the spike's finding; the game's unit
//           disc cannot be tinted, its material is time-varying and exposes only 'Opacity').
//           The ring glides to each new spot within one send interval (CoopPresence sends 3 times a second), so it
//           moves without stops; a jump of more than 8 tiles or a floor snaps. The ring under a target pulses.
//           Hidden rings draw nothing (HiddenGame) and no one sees them in a cutscene (HideDuringCinematicView).
//---------------------------------------------------------------------------------------
class CoopPresenceRing extends Actor;

const KIND_CURSOR = 0;   // the hex brackets of the game's move cursor
const KIND_UNIT = 1;     // a full ring
const KIND_TARGET = 2;   // the game's "targeted" disc

const MESH_CURSOR = "UI_3D.CursorSet.S_MovePuck";
const MESH_UNIT = "UI_3D.CursorSet.S_MovePuckCircle";
const MESH_TARGET = "UI_3D.Unit.Unit_Select";
const MAT_TARGET = "UI_3D.Targeting.MIC_UnitTargeting";

const GLIDE_SECONDS = 0.3;
const SNAP_DISTANCE = 768.0;   // 8 tiles of 96 units
const SNAP_HEIGHT = 64.0;      // one floor
const PULSE_SPEED = 4.0;
const PULSE_SIZE = 0.08;

var StaticMeshComponent Marker;
var int Kind;
var int TintSlot;           // the player whose colour the ring has; -1 = none yet
var MaterialInterface BaseMaterial;
var vector Goal;
var float Speed;            // units per second toward Goal; 0 = at rest
var float BaseScale;
var float PulseClock;
var bool bShown;
var bool bOwnTag;          // a unit of the ring's player stands on it, so that unit's flag already shows the player's name

static function CoopPresenceRing Make(int RingKind)
{
	local CoopPresenceRing Ring;
	local StaticMesh Mesh;

	switch (RingKind)
	{
	case KIND_UNIT:   Mesh = StaticMesh(DynamicLoadObject(MESH_UNIT, class'StaticMesh')); break;
	case KIND_TARGET: Mesh = StaticMesh(DynamicLoadObject(MESH_TARGET, class'StaticMesh')); break;
	default:          Mesh = StaticMesh(DynamicLoadObject(MESH_CURSOR, class'StaticMesh')); break;
	}
	Ring = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopPresenceRing');
	Ring.Kind = RingKind;
	Ring.Marker.SetStaticMesh(Mesh);
	if (RingKind == KIND_TARGET)
	{
		Ring.Marker.SetMaterial(0, MaterialInterface(DynamicLoadObject(MAT_TARGET, class'MaterialInterface')));
	}
	Ring.BaseMaterial = Ring.Marker.GetMaterial(0);
	Ring.Marker.bTranslucentIgnoreFOW = true;
	return Ring;
}

// The ring's colour for a player's colour ("FDCE2B"): the instance's 'Color' takes the square of each channel, as the
// spike's rings did to look like the hex on screen.
static function LinearColor Tint(string Hex)
{
	local LinearColor C;
	local string Digits;
	local float R, G, B;

	Digits = "0123456789ABCDEF";
	Hex = Caps(Hex);
	R = float(InStr(Digits, Mid(Hex, 0, 1)) * 16 + InStr(Digits, Mid(Hex, 1, 1))) / 255.0;
	G = float(InStr(Digits, Mid(Hex, 2, 1)) * 16 + InStr(Digits, Mid(Hex, 3, 1))) / 255.0;
	B = float(InStr(Digits, Mid(Hex, 4, 1)) * 16 + InStr(Digits, Mid(Hex, 5, 1))) / 255.0;
	C.R = R * R;
	C.G = G * G;
	C.B = B * B;
	C.A = 1.0;
	return C;
}

// The spot on the floor under a world position, as CoopPingMark puts its marker: the game's pathing height over the
// floor, so the ring does not sink into it.
static function vector FloorSpot(vector Spot)
{
	Spot.Z = `XWORLD.GetFloorZForPosition(Spot) + class'XComPathingPawn'.default.PathHeightOffset;
	return Spot;
}

// A jump the ring does not glide: far, or to another floor (a glide there would go through the ceiling).
static function bool Snaps(vector From, vector To)
{
	return VSize2D(To - From) > SNAP_DISTANCE || Abs(To.Z - From.Z) >= SNAP_HEIGHT;
}

// Where a ring that moves toward To at Speed units a second is after DeltaTime.
static function vector NextStep(vector From, vector To, float MoveSpeed, float DeltaTime)
{
	if (VSize(To - From) <= MoveSpeed * DeltaTime)
	{
		return To;
	}
	return From + Normal(To - From) * MoveSpeed * DeltaTime;
}

// The ring goes to Spot (a floor spot) in PlayerSlot's colour, Scale times its size.
function Place(vector Spot, int PlayerSlot, float Scale)
{
	if (!bShown || Snaps(Location, Spot))
	{
		SetLocation(Spot);
		Speed = 0;
	}
	else
	{
		Speed = VSize(Spot - Location) / GLIDE_SECONDS;
	}
	Goal = Spot;
	BaseScale = Scale;
	SetDrawScale(Scale);
	if (PlayerSlot != TintSlot)
	{
		Retint(PlayerSlot);
	}
	bShown = true;
	Marker.SetHidden(false);
}

function Retint(int PlayerSlot)
{
	local MaterialInstanceConstant Instance;
	local LinearColor Color;

	Color = Tint(class'CoopUnitFlag'.static.OwnerColor(PlayerSlot));
	Marker.SetMaterial(0, BaseMaterial);
	Instance = Marker.CreateAndSetMaterialInstanceConstant(0);
	Instance.SetVectorParameterValue('Color', Color);
	TintSlot = PlayerSlot;
}

function Remove()
{
	bShown = false;
	Speed = 0;
	Marker.SetHidden(true);
}

event Tick(float DeltaTime)
{
	if (!bShown)
	{
		return;
	}
	if (Speed > 0)
	{
		SetLocation(NextStep(Location, Goal, Speed, DeltaTime));
	}
	if (Kind == KIND_TARGET)
	{
		PulseClock += DeltaTime;
		SetDrawScale(BaseScale * (1.0 + PULSE_SIZE * (1.0 + Sin(PulseClock * PULSE_SPEED))));
	}
}

// The renderer drew the ring in the last 0.3 s (as CoopPingMark's marker is judged): in the camera's view and shown.
function bool Drawn()
{
	return bShown && WorldInfo.TimeSeconds - Marker.LastRenderTime < 0.3f;
}

defaultproperties
{
	Begin Object Class=StaticMeshComponent Name=RingMesh
		CastShadow=FALSE
		CollideActors=FALSE
		BlockActors=FALSE
		BlockZeroExtent=FALSE
		BlockNonZeroExtent=FALSE
		BlockRigidBody=FALSE
		HiddenGame=TRUE
		HideDuringCinematicView=TRUE
	End Object
	Marker=RingMesh
	Components.Add(RingMesh)
	TintSlot=-1
	BaseScale=1.0
}
