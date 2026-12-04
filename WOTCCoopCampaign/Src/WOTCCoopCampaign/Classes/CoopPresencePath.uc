//---------------------------------------------------------------------------------------
//  FILE:    CoopPresencePath.uc
//  PURPOSE: The ribbon of the move the player whose turn the watcher sees plans (CoopPresenceView), in their colour,
//           from their soldier to their cursor. Drawn as the game draws the grenade's arc without a pathing pawn
//           (XComPrecomputedPath): an XComRenderablePathComponent fed a spline every Tick. The spline holds the corners
//           of the holder's own pulled path (CoopPresence): a watcher's world is stale, so it cannot compute the path
//           itself. The ribbon material is the game's, with a child instance in the player's colour.
//           A local Actor; nothing here writes a game state. If the ribbon fails the cursor ring still shows.
//---------------------------------------------------------------------------------------
class CoopPresencePath extends Actor;

const MAT_RIBBON = "UI_3D.CursorSet.CursorRibbon";
const RIBBON_WIDTH = 3.0;    // the game's own ribbon is 2

var XComRenderablePathComponent Ribbon;
var InterpCurveVector Spline;
var MaterialInstanceConstant Tinted;
var float Length;
var int Points;
var int TintSlot;       // the player whose colour the ribbon has; -1 = none yet
var bool bReady;

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	Ribbon = new class'XComRenderablePathComponent';
	Ribbon.iPathLengthOffset = -2;
	Ribbon.fEmitterTimeStep = 10;
	Ribbon.fRibbonWidth = RIBBON_WIDTH;
	Ribbon.bTranslucentIgnoreFOW = true;
	Ribbon.SetHidden(true);
	AttachComponent(Ribbon);
}

// The ribbon through Pts (world points, at least two) in PlayerSlot's colour.
function Show(array<vector> Pts, int PlayerSlot)
{
	local InterpCurvePointVector P;
	local float Run;
	local LinearColor Color;
	local int i;

	Spline.Points.Length = 0;
	for (i = 0; i < Pts.Length; i++)
	{
		if (i > 0)
		{
			Run += VSize(Pts[i] - Pts[i - 1]);
		}
		P.InVal = Run;
		P.OutVal = Pts[i];
		P.InterpMode = CIM_Linear;
		P.ArriveTangent = vect(0, 0, 0);
		P.LeaveTangent = vect(0, 0, 0);
		Spline.Points.AddItem(P);
	}
	Spline.InterpMethod = IMT_UseFixedTangentEvalAndNewAutoTangents;
	Length = Run;
	Points = Pts.Length;
	if (PlayerSlot != TintSlot || Tinted == none)
	{
		Tinted = new(self) class'MaterialInstanceConstant';
		Tinted.SetParent(MaterialInterface(DynamicLoadObject(MAT_RIBBON, class'MaterialInterface')));
		Color = class'CoopPresenceRing'.static.Tint(class'CoopUnitFlag'.static.OwnerColor(PlayerSlot));
		Tinted.SetVectorParameterValue('Color', Color);
		Ribbon.SetMaterial(Tinted);
		TintSlot = PlayerSlot;
	}
	Ribbon.SetHidden(false);
	bReady = true;
}

function Remove()
{
	bReady = false;
	Points = 0;
	Ribbon.SetHidden(true);
}

event Tick(float DeltaTime)
{
	if (bReady)
	{
		Ribbon.UpdatePathRenderData(Spline, Length, none, `CAMERASTACK.GetCameraLocationAndOrientation().Location);
	}
}

function bool Drawn()
{
	return bReady && WorldInfo.TimeSeconds - Ribbon.LastRenderTime < 0.3f;
}

defaultproperties
{
	TintSlot=-1
}
