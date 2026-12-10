//---------------------------------------------------------------------------------------
//  FILE:    CoopViewWatch.uc
//  PURPOSE: Test runs only: the view of the mission's camera as the player sees it (the camera's last drawn point of
//           view, Camera.GetCameraViewPoint), measured against the unit the mission's start camera looks at
//           (X2Action_InitCamera.InitCamera; CoopPresenceSteps.CameraFirstUnit). Result lines use the 'CoopView' tag.
//           "@viewaway TILES" scrolls the view as a player's scroll does (X2CameraStack.RawScrollCameras), from that
//           unit toward the map's middle (the scroll stops at the map's edge, X2Camera_FollowMouseCursor
//           .ClampLookAtToWorldBounds), until the floor point at the view's centre lies TILES tiles from it, and waits
//           until it does (10 s); a view that stays nearer ends the run at this step.
//           "@viewwatch SECONDS" logs, for SECONDS seconds on this mission map while the harness goes on with its next
//           steps, the view in each frame that differs from the last one logged by half a tile at its centre, by a
//           degree of yaw, or in whether the camera stack holds a timed look at an actor (X2Camera_LookAtActorTimed,
//           the start camera's class): "view: floor=X,Y,Z yaw=D first=ID first-tiles=T lookat-timed=false".
//---------------------------------------------------------------------------------------
class CoopViewWatch extends Actor;

const AWAY_WAIT_SECONDS = 10.0;
const MOVE_TILES = 0.5;
const TURN_DEGREES = 1.0;

var CoopHarness Harness;
var float AwayTiles;     // @viewaway: the distance from the first unit the wait wants
var float WaitLeft;
var float EndAt;         // @viewwatch: WorldInfo.RealTimeSeconds of the watch's end; 0 for @viewaway
var vector LastFloor;
var float LastYaw;
var bool bLastTimed, bLogged;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local CoopViewWatch Watch;

	if (Left(Cmd, 9) ~= "viewaway ")
	{
		Watch = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopViewWatch');
		Watch.StartAway(float(Mid(Cmd, 9)));
		return true;
	}
	if (Left(Cmd, 10) ~= "viewwatch ")
	{
		Watch = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopViewWatch');
		Watch.EndAt = Watch.WorldInfo.RealTimeSeconds + float(Mid(Cmd, 10));
		`log("view watch begins:" @ Mid(Cmd, 10) @ "s",, 'CoopView');
		return true;
	}
	return false;
}

// The feet of the unit the mission's start camera looks at; false when it has no pawn
static function bool FirstUnitAt(out int First, out vector At)
{
	local XGUnit Unit;

	First = class'CoopPresenceSteps'.static.CameraFirstUnit();
	Unit = XGUnit(`XCOMHISTORY.GetVisualizer(First));
	if (Unit == none || Unit.GetPawn() == none)
	{
		return false;
	}
	At = Unit.GetPawn().Location;
	return true;
}

// The point at height Z on the view's line of sight (the floor at the view's centre), and the view's yaw in degrees
static function vector ViewFloor(float Z, out float Yaw)
{
	local vector Eye, Dir;
	local rotator Rot;

	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().PlayerCamera.GetCameraViewPoint(Eye, Rot);
	Yaw = float(Rot.Yaw & 65535) * UnrRotToDeg;
	Dir = vector(Rot);
	return (Dir.Z < -0.01) ? Eye + Dir * ((Z - Eye.Z) / Dir.Z) : Eye;
}

// The world offset Delta as the screen offset a scroll takes at this yaw (X2Camera_FollowMouseCursor.InternalScrollCamera)
static function vector2D ScrollOffset(vector Delta, float Yaw)
{
	local vector2D Offset;
	local float Rad;

	Rad = Yaw * DegToRad;
	Offset.X = -Delta.X * Sin(Rad) + Delta.Y * Cos(Rad);
	Offset.Y = Delta.X * Cos(Rad) + Delta.Y * Sin(Rad);
	return Offset;
}

function StartAway(float Tiles)
{
	local vector Unit, Floor, Away, Delta;
	local TTile Middle;
	local float Yaw;
	local int First;

	AwayTiles = Tiles;
	WaitLeft = AWAY_WAIT_SECONDS;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = 'ViewAway';
	`log("waitviewaway" @ int(WaitLeft),, 'CoopView');
	if (FirstUnitAt(First, Unit))
	{
		Floor = ViewFloor(Unit.Z, Yaw);
		Middle.X = `XWORLD.NumX / 2;
		Middle.Y = `XWORLD.NumY / 2;
		Away = `XWORLD.GetPositionFromTileCoordinates(Middle) - Unit;
		Away.Z = 0;
		if (VSize2D(Away) < `TILESTOUNITS(1))
		{
			Away = vector(MakeRotator(0, int(Yaw * DegToUnrRot), 0));
		}
		Delta = Unit + Normal(Away) * `TILESTOUNITS(Tiles) - Floor;
		Delta.Z = 0;
		`CAMERASTACK.RawScrollCameras(ScrollOffset(Delta, Yaw));
		`log("viewaway: scrolled the view by" @ `UNITSTOTILES(VSize2D(Delta)) @ "tiles away from unit" @ First,, 'CoopView');
	}
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollAway));
}

function PollAway()
{
	local vector Unit;
	local float Yaw, Tiles;
	local int First;
	local bool bMet;
	local string Result;

	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	Tiles = FirstUnitAt(First, Unit) ? `UNITSTOTILES(VSize2D(ViewFloor(Unit.Z, Yaw) - Unit)) : -1.0;
	bMet = Tiles >= AwayTiles - 1.0;
	if (!bMet && WaitLeft > 0)
	{
		return;
	}
	ClearTimer(nameof(PollAway));
	Result = bMet ? "met" : ("the view's centre stays" @ Tiles @ "tiles from unit" @ First $ ", not" @ AwayTiles);
	`log("wait ViewAway" @ (bMet ? "met" : "FAILED:" @ Result) $ ": the view's centre is" @ Tiles @ "tiles from unit" @ First,, 'CoopHarness');
	// a result other than "met" stops the run at this step (coopkit.runner)
	Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", "ViewAway") $ "," $ class'CoopHarness'.static.JStr("result", Result));
	Harness.WaitKind = '';
	Harness.ScheduleNext();
	Destroy();
}

event Tick(float DeltaTime)
{
	local vector Unit, Floor;
	local float Yaw, Turn;
	local int First;
	local bool bTimed;

	if (EndAt <= 0)
	{
		return;
	}
	if (WorldInfo.RealTimeSeconds >= EndAt)
	{
		`log("view watch ends",, 'CoopView');
		Destroy();
		return;
	}
	if (!FirstUnitAt(First, Unit))
	{
		return;
	}
	Floor = ViewFloor(Unit.Z, Yaw);
	bTimed = `CAMERASTACK.ContainsCameraOfClass('X2Camera_LookAtActorTimed');
	Turn = Abs(Yaw - LastYaw);
	Turn = FMin(Turn, 360.0 - Turn);
	if (bLogged && VSize2D(Floor - LastFloor) < `TILESTOUNITS(MOVE_TILES) && Turn < TURN_DEGREES && bTimed == bLastTimed)
	{
		return;
	}
	bLogged = true;
	LastFloor = Floor;
	LastYaw = Yaw;
	bLastTimed = bTimed;
	`log("view: floor=" $ int(Floor.X) $ "," $ int(Floor.Y) $ "," $ int(Floor.Z) @ "yaw=" $ int(Yaw) @ "first=" $ First
		@ "first-tiles=" $ `UNITSTOTILES(VSize2D(Floor - Unit)) @ "lookat-timed=" $ class'CoopFormat'.static.BoolStr(bTimed),, 'CoopView');
}

defaultproperties
{
	bAlwaysTick=true
}
