//---------------------------------------------------------------------------------------
//  FILE:    CoopDrawn.uc
//  PURPOSE: What the game's screen shows, read from Flash: whether a panel is drawn, a clip's rect in stage units, and
//           a unit's flag and body on the screen in UI units. CoopWaitPanel places its list with them; the lab harness
//           (WOTCCoopLabHarness, CoopContentTests) logs the same rects for its shots. LogText writes a "shot: drawn"
//           line, which lab tests read for text a co-op control shows.
//---------------------------------------------------------------------------------------
class CoopDrawn extends Object;

// A unit's flag (UIUnitFlag): the Flash size of its clip counts its hidden parts, so the flag is taken as 210 by 45 from
// its clip's corner.
const FLAG_W = 210;
const FLAG_H = 45;
// A unit's foot and head: its pawn's location this much lower and higher.
const FOOT_DROP = 48;
const HEAD_RISE = 72;

static function LogText(name Panel, UIScreen Screen, string Text)
{
	`log("shot: drawn" @ Panel @ "on" @ Screen.Class.Name $ ":" @ Text,, 'CoopContent');
}

// The Flash clip at Path: its top left corner and size in stage units, from the _x, _y, _width and _height of the clips
// along the path, each clip scaling the ones below it. False when a clip on the path is hidden or clear.
static function bool ClipRect(UIMovie Movie, string Path, out int X0, out int Y0, out int W, out int H)
{
	local array<string> Names;
	local string Prefix;
	local float X, Y, ScaleX, ScaleY;
	local int i;

	Names = SplitString(Path, ".", true);
	ScaleX = 1.0;
	ScaleY = 1.0;
	for (i = 0; i < Names.Length; i++)
	{
		if (i == 0)
		{
			Prefix = Names[0];
		}
		else
		{
			Prefix = Prefix $ "." $ Names[i];
		}
		if (!Movie.GetVariableBool(Prefix $ "._visible") || Movie.GetVariableNumber(Prefix $ "._alpha") <= 0)
		{
			return false;
		}
		X += Movie.GetVariableNumber(Prefix $ "._x") * ScaleX;
		Y += Movie.GetVariableNumber(Prefix $ "._y") * ScaleY;
		if (i < Names.Length - 1)
		{
			ScaleX *= Movie.GetVariableNumber(Prefix $ "._xscale") / 100.0;
			ScaleY *= Movie.GetVariableNumber(Prefix $ "._yscale") / 100.0;
		}
	}
	X0 = int(X);
	Y0 = int(Y);
	W = int(Movie.GetVariableNumber(Prefix $ "._width") * ScaleX);
	H = int(Movie.GetVariableNumber(Prefix $ "._height") * ScaleY);
	return Names.Length > 0;
}

// A unit's flag on the screen, in UI units: FLAG_W by FLAG_H from its clip's corner. False while the flag does not show.
static function bool UnitFlagRect(XComPresentationLayer Pres, XGUnit Unit, out int X0, out int Y0, out int W, out int H)
{
	local UIUnitFlag Flag;

	Flag = Pres.m_kUnitFlagManager != none ? Pres.m_kUnitFlagManager.GetFlagForObjectID(Unit.ObjectID) : none;
	if (Flag == none || !Flag.bIsInited || !Drawn(Flag) || !ClipRect(Flag.Movie, string(Flag.MCPath), X0, Y0, W, H))
	{
		return false;
	}
	W = FLAG_W;
	H = FLAG_H;
	return true;
}

// A unit's foot on the screen, in UI units. False while it is off the screen.
static function bool UnitFootAt(XComPresentationLayer Pres, XGUnit Unit, out Vector2D At)
{
	local Vector Foot;
	local Vector2D Raw;

	Foot = Unit.GetPawn().Location;
	Foot.Z -= FOOT_DROP;
	if (!class'UIUtilities'.static.IsOnScreen(Foot, Raw, 0, 0))
	{
		return false;
	}
	At = Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(Raw.X, Raw.Y, false);
	return true;
}

// A unit's body on the screen, in UI units: 80 wide around its foot, from its head to its foot. False while its foot or
// its head is off the screen.
static function bool UnitBodyRect(XComPresentationLayer Pres, XGUnit Unit, out int X0, out int Y0, out int W, out int H)
{
	local Vector Head;
	local Vector2D FootAt, HeadAt, Raw;

	Head = Unit.GetPawn().Location;
	Head.Z += HEAD_RISE;
	if (!UnitFootAt(Pres, Unit, FootAt) || !class'UIUtilities'.static.IsOnScreen(Head, Raw, 0, 0))
	{
		return false;
	}
	HeadAt = Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(Raw.X, Raw.Y, false);
	X0 = int(FootAt.X) - 40;
	Y0 = int(HeadAt.Y);
	W = 80;
	H = int(FootAt.Y) - Y0;
	return true;
}

// The panel's Flash clip and every clip it sits in are shown, in a movie that is shown. The clips decide, not the
// panels' script flags: the main menu's UIShell is shown in script from the menu's load while its clip stays hidden
// for the menu's first seconds, and a screen's own UIPanel.Remove marks it removed in script while its clip stays
// on screen (UIMovie.RemoveScreen takes it out).
static function bool Drawn(UIPanel Panel)
{
	local UIPanel Up;

	for (Up = Panel; Up != none; Up = Up.ParentPanel)
	{
		if (Up.Movie == none || !Up.Movie.GetVariableBool(string(Up.MCPath) $ "._visible")
			|| Up.Movie.GetVariableNumber(string(Up.MCPath) $ "._alpha") <= 0)
		{
			return false;
		}
	}
	return Panel.Screen != none && Panel.Screen.Movie != none && Panel.Screen.Movie.bIsVisible;
}
