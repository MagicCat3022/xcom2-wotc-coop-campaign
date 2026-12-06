//---------------------------------------------------------------------------------------
//  FILE:    CoopPresenceSteps.uc
//  PURPOSE: Harness commands for the presence marks and notices of a mission (CoopPresenceView; the gallery and the
//           lab tests that watch another player's turn): the cursor on a tile as a mouse puts it there (@hovermove),
//           and waits for what the watcher's screen shows (@waitpresence, @waitnotice). The waits hold the harness's
//           step list (CoopHarness.WaitKind). Result lines use the 'CoopPresence' tag.
//---------------------------------------------------------------------------------------
class CoopPresenceSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 60;
const HOVER_SECONDS = 14;

var CoopHarness Harness;
var name Mode;          // the wait under way: 'Marks' or 'Notice'
var string WaitText;
var float WaitLeft;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;
	local CoopPresenceSteps Steps;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "hovermove" && Parts.Length > 2)
	{
		// "@hovermove SPEC TILES [S]": the soldier of SPEC is selected and the 3D cursor goes to a tile TILES tiles of
		// movement away that it can reach, so its path shows as a mouse over that tile makes it (no mouse in the lab).
		// The cursor is held there each frame for S seconds (default 14), as the mouse's pick moves it every frame
		EnsureSpawned().HoverMove(Parts[1], int(Parts[2]), Parts.Length > 3 ? float(Parts[3]) : float(HOVER_SECONDS));
	}
	else if (Parts[0] ~= "hoverunit" && Parts.Length > 2)
	{
		// "@hoverunit SPEC OVERSPEC [S]": the soldier of SPEC is selected and the cursor stands on the tile of OVERSPEC's unit
		// (no path shows over an occupied tile: the marks are the look-around state), kept there as @hovermove does
		EnsureSpawned().HoverUnit(Parts[1], Parts[2], Parts.Length > 3 ? float(Parts[3]) : float(HOVER_SECONDS));
	}
	else if (Parts[0] ~= "hoverstop")
	{
		// "@hoverstop": the cursor is left where it is
		if (EnsureSpawned().Controller() != none)
		{
			EnsureSpawned().Controller().HoldCursor(vect(0, 0, 0), 0);
		}
	}
	else if (Parts[0] ~= "lookmarks")
	{
		// "@lookmarks": the camera looks at the middle of another player's marks for 6 s (for a @shot): the lab's
		// watcher has no player to move its camera to where the marks are
		LookAtMarks();
	}
	else if (Parts[0] ~= "cancelaim")
	{
		// "@cancelaim": a player's Escape in the shot HUD (@lookshot leaves it raised)
		EnsureSpawned().CancelAim();
	}
	else if (Parts[0] ~= "waitpresence" && Parts.Length > 1)
	{
		// "@waitpresence look|move|aim|off|on [S]": until the marks of another player show that state ("on": any marks;
		// "off": no player's)
		Steps = EnsureSpawned();
		Steps.WaitText = Locs(Parts[1]);
		Steps.StartWait('Marks', Parts.Length > 2 ? float(Parts[2]) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "waitnotice" && Parts.Length > 1)
	{
		// "@waitnotice TEXT": until one of the game's notices shows TEXT (any case) in its title or subtitle
		Steps = EnsureSpawned();
		Steps.WaitText = Mid(Cmd, 11);
		Steps.StartWait('Notice', DEFAULT_WAIT_SECONDS);
	}
	else
	{
		return false;
	}
	return true;
}

static function CoopPresenceSteps EnsureSpawned()
{
	local CoopPresenceSteps Steps;
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.AllActors(class'CoopPresenceSteps', Steps)
	{
		return Steps;
	}
	return World.Spawn(class'CoopPresenceSteps');
}

function HoverMove(string Spec, int Tiles, float Seconds)
{
	local XComGameState_Unit Unit;
	local XGUnit Vis;
	local array<TTile> Path;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Vis == none || Controller() == none)
	{
		`log("hovermove failed: unit=" $ (Unit != none) @ "visualizer=" $ (Vis != none),, 'CoopPresence');
		return;
	}
	class'CoopContentTests'.static.TrySelect(Spec);
	class'CoopContentTests'.static.PathOfLength(Unit, Vis, Tiles, Path);
	if (Path.Length < 2)
	{
		`log("hovermove failed: no path of" @ Tiles @ "tiles",, 'CoopPresence');
		return;
	}
	Controller().HoldCursor(`XWORLD.GetPositionFromTileCoordinates(Path[Path.Length - 1]), Seconds);
	`log("hovermove unit=" $ Unit.ObjectID @ "from" @ class'CoopContentTests'.static.TileStr(Unit.TileLocation) @ "to"
		@ class'CoopContentTests'.static.TileStr(Path[Path.Length - 1]),, 'CoopPresence');
}

// The soldier of Spec is selected and the cursor stands on the tile of the unit of OverSpec.
function HoverUnit(string Spec, string OverSpec, float Seconds)
{
	local XComGameState_Unit Over;

	Over = class'CoopContentTests'.static.FindUnit(OverSpec);
	if (Over == none || Controller() == none || class'CoopContentTests'.static.FindUnit(Spec) == none)
	{
		`log("hoverunit failed: over=" $ (Over != none) @ "controller=" $ (Controller() != none),, 'CoopPresence');
		return;
	}
	class'CoopContentTests'.static.TrySelect(Spec);
	Controller().HoldCursor(`XWORLD.GetPositionFromTileCoordinates(Over.TileLocation), Seconds);
	`log("hoverunit" @ Spec @ "over unit" @ Over.ObjectID @ "at" @ class'CoopContentTests'.static.TileStr(Over.TileLocation),, 'CoopPresence');
}

function CoopTacticalController Controller()
{
	return CoopTacticalController(WorldInfo.GetALocalPlayerController());
}

function CancelAim()
{
	local UITacticalHUD HUD;

	HUD = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres()).GetTacticalHUD();
	if (HUD != none && HUD.IsMenuRaised())
	{
		HUD.CancelTargetingAction();
	}
	`log("cancelaim: raised=" $ class'CoopHarness'.static.BoolStr(HUD != none && HUD.IsMenuRaised()),, 'CoopPresence');
}

// The camera looks at the middle of the soldier and of what the first player with marks marks: the target they aim at,
// else their cursor.
static function LookAtMarks()
{
	local X2Camera_LookAtLocationTimed LookAt;
	local CoopPresence.PresenceMarks Marks;
	local vector Sum;
	local int Count, Slot;

	for (Slot = 0; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopPresence'.static.Current(Slot))
		{
			Marks = class'CoopPresence'.static.Of(Slot);
			break;
		}
	}
	if (!IsZero(Marks.UnitPos))
	{
		Sum += Marks.UnitPos;
		Count++;
	}
	if (Marks.Doing == class'CoopPresence'.const.DO_AIM && !IsZero(Marks.TargetPos))
	{
		Sum += Marks.TargetPos;
		Count++;
	}
	else if (!IsZero(Marks.Cursor))
	{
		Sum += Marks.Cursor;
		Count++;
	}
	if (Count == 0)
	{
		`log("lookmarks failed: no marks",, 'CoopPresence');
		return;
	}
	LookAt = new class'X2Camera_LookAtLocationTimed';
	LookAt.LookAtDuration = 6.0f;
	LookAt.UseTether = false;
	LookAt.LookAtLocation = Sum / float(Count);
	`CAMERASTACK.AddCamera(LookAt);
	`log("lookmarks at" @ LookAt.LookAtLocation,, 'CoopPresence');
}

function StartWait(name Kind, float Seconds)
{
	Mode = Kind;
	WaitLeft = Seconds;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ WaitText @ int(Seconds),, 'CoopPresence');
	SetTimer(0.5f, true, nameof(PollWait));
}

function PollWait()
{
	local bool bMet;

	if (Mode == 'Marks')
	{
		bMet = class'CoopPresenceView'.static.MarksShow(self, WaitText);
	}
	else
	{
		bMet = NoticeShown(WaitText);
	}
	WaitLeft -= 0.5f;
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		`log("wait" @ Mode @ WaitText @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// One of the game's notices shows Text (any case) in its title or its subtitle.
static function bool NoticeShown(string Text)
{
	local XComPresentationLayerBase Pres;
	local int i;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres == none || Pres.m_kEventNotices == none)
	{
		return false;
	}
	for (i = 0; i < Pres.m_kEventNotices.Notices.Length; i++)
	{
		if (InStr(Locs(Pres.m_kEventNotices.Notices[i].DisplayString @ Pres.m_kEventNotices.Notices[i].Label), Locs(Text)) != INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}
