//---------------------------------------------------------------------------------------
//  FILE:    CoopViewWatch.uc
//  PURPOSE: Test runs only: the view of the mission's camera as the player sees it (the camera's last drawn point of
//           view, Camera.GetCameraViewPoint), measured against the unit the mission's start camera looks at
//           (X2Action_InitCamera.InitCamera; CoopPresenceSteps.CameraFirstUnit). Result lines use the 'CoopView' tag.
//           "@viewaway TILES" scrolls the view as a player's scroll does (X2CameraStack.RawScrollCameras) from that
//           unit toward the map's middle until the floor point at the view's centre lies TILES tiles from it, and waits
//           (10 s) until the view stands there still; a view that is not there by then ends the run at this step, with
//           the reason. A scroll reaches only the free camera (X2Camera_FollowMouseCursor; X2Camera.RawScrollCamera does
//           nothing), and the free camera takes it only while the visualizer is idle (ShouldScrollCamera). The step
//           scrolls once the camera stack holds no timed look at an actor (X2Camera_LookAtActorTimed: the mission's
//           start camera, which a guest's mission entry runs for the first unit, and after which the free camera
//           centres on the selected soldier), the visualizer is idle and the view has stood still for STILL_POLLS
//           polls, and again each time the view stands still short of the distance. Where the world's bounds leave
//           less than TILES tiles that way (the free camera clamps its look-at point to them,
//           ClampLookAtToWorldBounds), the scroll goes the other way or stops EDGE_TILES short of them; a distance
//           under MIN_AWAY_TILES ends the run at this step.
//           "@viewwatch SECONDS" logs, for SECONDS seconds on this mission map while the harness goes on with its next
//           steps, the view in each frame that differs from the last one logged by half a tile at its centre, by a
//           degree of yaw, or in whether the camera stack holds a timed look at an actor (X2Camera_LookAtActorTimed,
//           the start camera's class): "view: floor=X,Y,Z yaw=D first=ID first-tiles=T lookat-timed=false".
//---------------------------------------------------------------------------------------
class CoopViewWatch extends Actor;

const AWAY_WAIT_SECONDS = 10.0;
// @viewaway: the polls (POLL_SECONDS each) the view stands still before the step scrolls or ends
const STILL_POLLS = 3;
const MIN_AWAY_TILES = 4.0;
const EDGE_TILES = 2.0;
const MOVE_TILES = 0.5;
const TURN_DEGREES = 1.0;

var CoopHarness Harness;
var float AwayTiles;     // @viewaway: the distance from the first unit the step asks for
var float AwayGoal;      // @viewaway: the distance it scrolls to: AwayTiles, or what the world's bounds leave
var vector AwayDir;      // @viewaway: the horizontal unit vector from the first unit the scroll goes along
var float WaitLeft;
var float EndAt;         // @viewwatch: WorldInfo.RealTimeSeconds of the watch's end; 0 for @viewaway
var vector LastFloor;    // @viewwatch: the floor point of the last view logged; @viewaway: where the view has stood
var float LastYaw;
var int StillPolls;      // @viewaway: the polls the view has stood within MOVE_TILES and TURN_DEGREES of LastFloor
var int Scrolls;         // @viewaway: the scrolls sent
var bool bLastTimed, bLogged;
var bool bScrollTook;    // @viewaway: the view moved after a scroll
var bool bLastBusy;      // @viewaway: the visualizer's state at the last change logged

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
	AwayTiles = Tiles;
	WaitLeft = AWAY_WAIT_SECONDS;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = 'ViewAway';
	`log("waitviewaway" @ int(WaitLeft),, 'CoopView');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollAway));
}

// The distance in units from point P along the horizontal unit vector Dir to the world's bounds, where the free camera
// clamps its look-at point (X2Camera_FollowMouseCursor.ClampLookAtToWorldBounds)
static function float RoomAlong(vector P, vector Dir)
{
	local XComWorldData WorldData;
	local vector Low, High;
	local float Room;

	WorldData = `XWORLD;
	Low = WorldData.Volume.CollisionComponent.Bounds.Origin - WorldData.Volume.CollisionComponent.Bounds.BoxExtent;
	High = WorldData.Volume.CollisionComponent.Bounds.Origin + WorldData.Volume.CollisionComponent.Bounds.BoxExtent;
	Room = 1000000.0;
	if (Dir.X > 0.001)
	{
		Room = FMin(Room, (High.X - P.X) / Dir.X);
	}
	else if (Dir.X < -0.001)
	{
		Room = FMin(Room, (Low.X - P.X) / Dir.X);
	}
	if (Dir.Y > 0.001)
	{
		Room = FMin(Room, (High.Y - P.Y) / Dir.Y);
	}
	else if (Dir.Y < -0.001)
	{
		Room = FMin(Room, (Low.Y - P.Y) / Dir.Y);
	}
	return Room;
}

// The way the scroll goes from the unit: toward the map's middle, or the other way when that leaves less than AwayTiles
// of room and the other way leaves more. AwayGoal is AwayTiles, or what the room leaves short of the bounds.
function ChooseAway(vector Unit, float Yaw)
{
	local TTile Middle;
	local float Room, Other;

	Middle.X = `XWORLD.NumX / 2;
	Middle.Y = `XWORLD.NumY / 2;
	AwayDir = `XWORLD.GetPositionFromTileCoordinates(Middle) - Unit;
	AwayDir.Z = 0;
	if (VSize2D(AwayDir) < `TILESTOUNITS(1))
	{
		AwayDir = vector(MakeRotator(0, int(Yaw * DegToUnrRot), 0));
		AwayDir.Z = 0;
	}
	AwayDir = Normal(AwayDir);
	Room = RoomAlong(Unit, AwayDir);
	Other = RoomAlong(Unit, -AwayDir);
	if (Room < `TILESTOUNITS(AwayTiles + EDGE_TILES) && Other > Room)
	{
		AwayDir = -AwayDir;
		Room = Other;
	}
	AwayGoal = FMin(AwayTiles, `UNITSTOTILES(Room) - EDGE_TILES);
}

// A poll: how far the view lies from the first unit and whether it stands still, then the end of the step or a scroll.
function PollAway()
{
	local vector Unit, Floor, Delta;
	local float Yaw, Tiles, Turn;
	local int First;
	local bool bPawn, bTimed, bBusy, bAway;

	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	bTimed = `CAMERASTACK.ContainsCameraOfClass('X2Camera_LookAtActorTimed');
	bBusy = class'XComGameStateVisualizationMgr'.static.VisualizerBusy();
	bPawn = FirstUnitAt(First, Unit);
	if (bTimed != bLastTimed || bBusy != bLastBusy)
	{
		bLastTimed = bTimed;
		bLastBusy = bBusy;
		`log("viewaway: after" @ (AWAY_WAIT_SECONDS - WaitLeft) @ "s the camera stack holds a timed look:"
			@ class'CoopFormat'.static.BoolStr(bTimed) @ "and the visualizer is busy:"
			@ class'CoopFormat'.static.BoolStr(bBusy),, 'CoopView');
	}
	Tiles = -1.0;
	if (bPawn)
	{
		Floor = ViewFloor(Unit.Z, Yaw);
		Tiles = `UNITSTOTILES(VSize2D(Floor - Unit));
		if (AwayGoal <= 0)
		{
			ChooseAway(Unit, Yaw);
			if (AwayGoal < MIN_AWAY_TILES)
			{
				EndAway(false, "the world leaves" @ FMax(AwayGoal, 0.0) @ "tiles from unit" @ First @ "in either direction, under"
					@ MIN_AWAY_TILES);
				return;
			}
		}
		Turn = Abs(Yaw - LastYaw);
		Turn = FMin(Turn, 360.0 - Turn);
		if (bLogged && VSize2D(Floor - LastFloor) < `TILESTOUNITS(MOVE_TILES) && Turn < TURN_DEGREES)
		{
			StillPolls++;
		}
		else
		{
			bScrollTook = bScrollTook || Scrolls > 0;
			bLogged = true;
			LastFloor = Floor;
			LastYaw = Yaw;
			StillPolls = 0;
		}
		bAway = Tiles >= AwayGoal - 1.0;
		if (bAway && StillPolls >= STILL_POLLS && !bTimed)
		{
			EndAway(true, "the view's centre is" @ Tiles @ "tiles from unit" @ First @ "after" @ Scrolls @ "scrolls");
			return;
		}
		if (!bAway && StillPolls >= STILL_POLLS && !bTimed && !bBusy && WaitLeft > 0)
		{
			Delta = Unit + AwayDir * `TILESTOUNITS(AwayGoal) - Floor;
			Delta.Z = 0;
			`CAMERASTACK.RawScrollCameras(ScrollOffset(Delta, Yaw));
			Scrolls++;
			StillPolls = 0;
			`log("viewaway: scrolled the view by" @ `UNITSTOTILES(VSize2D(Delta)) @ "tiles away from unit" @ First @ "(goal" @ AwayGoal
				@ "tiles, scroll" @ Scrolls @ "after" @ (AWAY_WAIT_SECONDS - WaitLeft) @ "s)",, 'CoopView');
			`CAMERASTACK.DEBUGPrintCameraStack();
		}
	}
	if (WaitLeft <= 0)
	{
		`CAMERASTACK.DEBUGPrintCameraStack();
		EndAway(false, "the view's centre stays" @ Tiles @ "tiles from unit" @ First $ ", not"
			@ (AwayGoal > 0 ? AwayGoal : AwayTiles) $ ":" @ AwayWhy(bPawn, bTimed, bBusy));
	}
}

// Why the view is not where the step wants it when the wait runs out
function string AwayWhy(bool bPawn, bool bTimed, bool bBusy)
{
	if (!bPawn)
	{
		return "the first unit has no pawn";
	}
	if (bTimed)
	{
		return "the camera stack still holds a timed look at an actor, which takes no scroll";
	}
	if (bBusy)
	{
		return "the visualizer stays busy, and the free camera takes no scroll while it is";
	}
	if (StillPolls < STILL_POLLS)
	{
		return "the view keeps moving";
	}
	if (Scrolls == 0)
	{
		return "no scroll was sent";
	}
	return bScrollTook ? ("the view stands still after" @ Scrolls @ "scrolls, short of the goal")
		: (Scrolls @ "scrolls left the view where it was; the camera stack is in the log");
}

// The step's end; a result other than "met" stops the run at this step (coopkit.runner)
function EndAway(bool bMet, string Detail)
{
	ClearTimer(nameof(PollAway));
	`log("wait ViewAway" @ (bMet ? "met:" : "FAILED:") @ Detail,, 'CoopHarness');
	Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", "ViewAway") $ "," $ class'CoopHarness'.static.JStr("result",
		bMet ? "met" : Detail));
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
