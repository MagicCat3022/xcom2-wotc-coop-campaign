//---------------------------------------------------------------------------------------
//  FILE:    CoopWaitPanel.uc
//  PURPOSE: What this machine waits for (CoopStatusLine), sized to its text: every map, but not under the loading
//           overlay. It docks at the right edge, under the widget the screen has there: in a mission under the turn
//           counter (CoopTurnCounter.BottomY), on the Avenger and the menus under the co-op widget
//           (CoopBatonPanel.BottomY), left of the comm link's portrait. In a mission it docks at the left edge under the
//           game's objectives while the selected unit's flag or body stands in its spot at the right edge (UnitUnder),
//           and goes back once the unit is clear of that spot: the box never covers the soldier the player moves (the
//           guide's "handing" shot, run 20261207-063447, had it on the selected soldier's flag). Nothing of it sits
//           over the middle of the view.
//           It is a framed panel as the game's own (CoopPanelStyle.Frame, a WAITING header). It holds the host's
//           buttons that end a guest's wait (CoopDropWait): Take over now (a drop wait) and Start without Bob (a launch
//           wait; "them" for two or more). The text slides in and out (CoopMotion), so it sits in an unanchored clip of
//           this anchored holder.
//---------------------------------------------------------------------------------------
class CoopWaitPanel extends UIPanel;

const MAX_WIDTH = 470;        // a longer line wraps; the widest lines (the host's rejoin wait) take two or three
const MISSION_MARGIN = 10;    // from the screen's right edge in a mission: the turn counter's own margin
const OBJECTIVES_MARGIN = 10; // from the screen's left edge, docked under the objectives: the objectives' own margin
const GAP = 8;                // under the widget above, and the room kept clear around the selected unit (Covers)
const CHAR_PX = 8;            // UI px per character of the font (size 20), rounded up
const TEXT_PAD = 48;
const BUTTON_PAD = 16;
const LINE_HEIGHT = 26;
const BUTTON_HEIGHT = 34;
const PAD = 14;
const HEAD_H = 58;

var UIPanel Clip;
var UIBGBox Frame;
var UIX2PanelHeader Head;
var UIText Text;
var UIButton TakeOverButton, StartButton;
var string Shown;
var string ShownText;         // the lines the box shows now ("" while it is out)
var int PanelW;
var bool bLeft;               // docked at the left edge: a mission's selected unit stands in the box's spot at the right edge

simulated function CoopWaitPanel InitWait()
{
	InitPanel('CoopWait');
	AnchorTopRight();
	Clip = Spawn(class'UIPanel', self).InitPanel('CoopWaitClip');
	Frame = class'CoopPanelStyle'.static.Frame(Clip, 'CoopWaitBox', 0, 0, MAX_WIDTH, 40);
	Head = class'CoopPanelStyle'.static.Header(Clip, 'CoopWaitHeader', "WAITING", "", PAD, 12, MAX_WIDTH - 2 * PAD);
	Text = Spawn(class'UIText', Clip);
	Text.InitText('CoopWaitText', "");
	TakeOverButton = Spawn(class'UIButton', Clip);
	TakeOverButton.bAnimateOnInit = false;
	TakeOverButton.InitButton('CoopTakeOverButton', "Take over now", OnTakeOverClicked);
	TakeOverButton.OnSizeRealized = PlaceButtons;
	StartButton = Spawn(class'UIButton', Clip);
	StartButton.bAnimateOnInit = false;
	StartButton.InitButton('CoopStartWithoutButton', "Start without them", OnStartWithoutClicked);
	StartButton.OnSizeRealized = PlaceButtons;
	Clip.Hide();
	return self;
}

// The buttons' right ends line up with the frame's inner edge, once their widths are known.
simulated function PlaceButtons()
{
	local int Right;

	Right = PanelW - PAD;
	TakeOverButton.SetX(Right - TakeOverButton.Width);
	StartButton.SetX(Right - StartButton.Width);
}

// CoopHUDScreen's timer: what this machine waits for. Not under the loading overlay (CoopLoadingScreen), which says it
// there. In a mission it goes under the turn counter, else under the co-op widget. The dock is read at each
// refresh: the comm link moves the counters, and the counter hides in an enemy turn.
simulated function Refresh()
{
	local string S;
	local bool bMission;
	local int Margin;

	S = class'CoopStatusLine'.static.Text();
	class'CoopStatusLine'.static.LogChange(S);
	if (class'CoopMissionLoading'.default.bActive && !class'CoopSession'.static.InTactical())
	{
		S = "";
	}
	bMission = class'CoopSession'.static.InTactical();
	Margin = bMission ? MISSION_MARGIN : class'CoopBatonPanel'.const.EdgeGap;
	ShowLines(S, (bMission ? class'CoopTurnCounter'.static.BottomY(self) : class'CoopBatonPanel'.static.BottomY(self)) + GAP, Margin);
}

// For the test harness (@waitline): Line shows in this map's wait box, or no box shows the status line here (no co-op
// HUD yet, or under the loading overlay, which says it in its own words).
static function bool ShowsLine(Actor AnyActor, string Line)
{
	local CoopHUDScreen HUD;

	foreach AnyActor.DynamicActors(class'CoopHUDScreen', HUD)
	{
		if (HUD.WaitPanel == none || (class'CoopMissionLoading'.default.bActive && !class'CoopSession'.static.InTactical()))
		{
			return true;
		}
		return InStr(Locs(HUD.WaitPanel.ShownText), Locs(Line)) != INDEX_NONE;
	}
	return true;
}

// The width of a text whose longest line has Chars characters; a longer line wraps.
static function int WidthFor(int Chars)
{
	return Min(Chars * CHAR_PX + TEXT_PAD, MAX_WIDTH);
}

// The lines a text of Chars characters takes in a box Width wide.
static function int LinesFor(int Chars, int Width)
{
	return 1 + (Chars * CHAR_PX - 1) / (Width - TEXT_PAD);
}

// S: the lines to show, joined with "<br/>" ("" hides the panel); Y: the UI y of its top; Margin: from the screen's right
// edge to its right end. In a mission, while the selected unit stands in that spot (UnitUnder), the box docks at the
// left edge under the objectives instead; the log says each move once.
simulated function ShowLines(string S, int Y, int Margin)
{
	local array<string> Lines;
	local string Line, Key, StartText, Under, Spot;
	local bool bTakeOver, bStart, bLeftNow;
	local int Width, Count, ButtonY, Height;

	bTakeOver = S != "" && class'CoopDropWait'.static.ShowTakeOver();
	bStart = S != "" && class'CoopDropWait'.static.ShowStartWithout();
	StartText = class'CoopDropWait'.static.StartWithoutText();
	ParseStringIntoArray(S, Lines, "<br/>", true);
	foreach Lines(Line)
	{
		Width = Max(Width, WidthFor(Len(Line)));
	}
	if (bStart)
	{
		Width = Max(Width, Len(StartText) * CHAR_PX + 2 * BUTTON_PAD + TEXT_PAD);
	}
	foreach Lines(Line)
	{
		Count += LinesFor(Len(Line), Width);
	}
	ButtonY = HEAD_H + 8 + Count * LINE_HEIGHT;
	Height = ButtonY + (bTakeOver ? BUTTON_HEIGHT + 4 : 0) + (bStart ? BUTTON_HEIGHT + 4 : 0) + 8;
	if (S != "" && class'CoopSession'.static.InTactical())
	{
		Spot = RectStr(Movie.UI_RES_X - Margin - Width, Y, Width, Height);
		Under = UnitUnder(Movie.UI_RES_X - Margin - Width, Y, Width, Height);
	}
	bLeftNow = Under != "";
	if (bLeftNow)
	{
		Y = ObjectivesBottomY() + GAP;
		Margin = OBJECTIVES_MARGIN;
	}
	Key = S $ "|" $ Y $ "|" $ Margin $ bTakeOver $ bStart $ StartText $ bLeftNow;
	if (Key == Shown)
	{
		return;
	}
	Shown = Key;
	ShownText = S;
	if (S == "")
	{
		class'CoopMotion'.static.SlideOut(Clip);
		return;
	}
	if (bLeftNow != bLeft)
	{
		bLeft = bLeftNow;
		class'CoopMotion'.static.HideNow(Clip);
		if (bLeft)
		{
			`log("wait box: docked at the left edge under the objectives: the selected unit's" @ Under
				@ "stands in its spot at the right edge" @ Spot,, 'CoopHUD');
			AnchorTopLeft();
		}
		else
		{
			`log("wait box: docked at the right edge again: the selected unit is clear of its spot there",, 'CoopHUD');
			AnchorTopRight();
		}
	}
	SetY(Y);
	PanelW = Width;
	StartButton.SetText(StartText);
	Text.SetWidth(Width - 2 * PAD);
	Text.SetPosition(PAD, HEAD_H);
	Text.SetHTMLText(class'CoopPanelStyle'.static.Styled(S, 20, "FFFFFF"));
	TakeOverButton.SetVisible(bTakeOver);
	StartButton.SetVisible(bStart);
	if (bTakeOver)
	{
		TakeOverButton.SetY(ButtonY);
		ButtonY += BUTTON_HEIGHT + 4;
	}
	if (bStart)
	{
		StartButton.SetY(ButtonY);
	}
	Frame.SetSize(Width, Height);
	Head.SetHeaderWidth(Width - 2 * PAD);
	PlaceButtons();
	Clip.SetX(bLeft ? Margin : -Width - Margin);
	class'CoopMotion'.static.SlideIn(Clip);
}

// The part of the selected unit that stands in the box's rectangle X0, Y0, W, H on the screen or within GAP of it (its
// flag, else its body: CoopContentTests.UnitFlagRect and UnitBodyRect), as "flag x=.. y=.. w=.. h=.."; "" for none.
simulated function string UnitUnder(int X0, int Y0, int W, int H)
{
	local XComPresentationLayer Pres;
	local XComTacticalController Controller;
	local XGUnit Unit;
	local int X, Y, UnitW, UnitH;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	Controller = XComTacticalController(GetALocalPlayerController());
	Unit = Controller != none ? Controller.GetActiveUnit() : none;
	if (Pres == none || Unit == none || Unit.GetPawn() == none)
	{
		return "";
	}
	if (class'CoopContentTests'.static.UnitFlagRect(Pres, Unit, X, Y, UnitW, UnitH) && Covers(X0, Y0, W, H, X, Y, UnitW, UnitH))
	{
		return "flag" @ RectStr(X, Y, UnitW, UnitH);
	}
	if (class'CoopContentTests'.static.UnitBodyRect(Pres, Unit, X, Y, UnitW, UnitH) && Covers(X0, Y0, W, H, X, Y, UnitW, UnitH))
	{
		return "body" @ RectStr(X, Y, UnitW, UnitH);
	}
	return "";
}

// A box at X0, Y0, W by H overlaps the rectangle X, Y, UnitW by UnitH, or stands within GAP of it.
static function bool Covers(int X0, int Y0, int W, int H, int X, int Y, int UnitW, int UnitH)
{
	return X0 - GAP < X + UnitW && X < X0 + W + GAP && Y0 - GAP < Y + UnitH && Y < Y0 + H + GAP;
}

static function string RectStr(int X, int Y, int W, int H)
{
	return "x=" $ X @ "y=" $ Y @ "w=" $ W @ "h=" $ H;
}

// The UI y under the game's objectives list (the mission HUD's top left); 0 while it does not show.
static function int ObjectivesBottomY()
{
	local XComPresentationLayer Pres;
	local UIObjectiveList List;
	local int X0, Y0, W, H;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	List = (Pres != none && Pres.GetTacticalHUD() != none) ? Pres.GetTacticalHUD().m_kObjectivesControl : none;
	if (List == none || !List.bIsInited || !class'CoopContentTests'.static.Drawn(List)
		|| !class'CoopContentTests'.static.ClipRect(List.Movie, string(List.MCPath), X0, Y0, W, H))
	{
		return 0;
	}
	return Y0 + H;
}

simulated function OnTakeOverClicked(UIButton Button)
{
	`log("Take over now pressed",, 'CoopHUD');
	class'CoopDropWait'.static.TakeOverAll();
}

simulated function OnStartWithoutClicked(UIButton Button)
{
	`log("Start without them pressed",, 'CoopHUD');
	class'CoopDropWait'.static.StartWithoutAll();
}
