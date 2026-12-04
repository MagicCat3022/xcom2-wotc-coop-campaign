//---------------------------------------------------------------------------------------
//  FILE:    CoopWaitPanel.uc
//  PURPOSE: What this machine waits for (CoopStatusLine), sized to its text: every map, but not under the loading
//           overlay. It docks at the right edge, under the widget the screen has there: in a mission under the turn
//           counter (CoopTurnCounter.BottomY), on the Avenger and the menus under the co-op widget
//           (CoopBatonPanel.BottomY), left of the comm link's portrait. Nothing of it sits over the middle of the view.
//           It is a framed panel as the game's own (CoopPanelStyle.Frame, a WAITING header). It holds the host's
//           buttons that end a guest's wait (CoopDropWait): Take over now (a drop wait) and Start without Bob (a launch
//           wait; "them" for two or more). The text slides in and out (CoopMotion), so it sits in an unanchored clip of
//           this anchored holder.
//---------------------------------------------------------------------------------------
class CoopWaitPanel extends UIPanel;

const MAX_WIDTH = 470;        // a longer line wraps; the widest lines (the host's rejoin wait) take two or three
const MISSION_MARGIN = 10;    // from the screen's right edge in a mission: the turn counter's own margin
const GAP = 8;                // under the widget above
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
var int PanelW;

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
// edge to its right end.
simulated function ShowLines(string S, int Y, int Margin)
{
	local array<string> Lines;
	local string Line, Key, StartText;
	local bool bTakeOver, bStart;
	local int Width, Count, ButtonY;

	bTakeOver = S != "" && class'CoopDropWait'.static.ShowTakeOver();
	bStart = S != "" && class'CoopDropWait'.static.ShowStartWithout();
	StartText = class'CoopDropWait'.static.StartWithoutText();
	Key = S $ "|" $ Y $ "|" $ Margin $ bTakeOver $ bStart $ StartText;
	if (Key == Shown)
	{
		return;
	}
	Shown = Key;
	SetY(Y);
	if (S == "")
	{
		class'CoopMotion'.static.SlideOut(Clip);
		return;
	}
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
	PanelW = Width;
	StartButton.SetText(StartText);
	Text.SetWidth(Width - 2 * PAD);
	Text.SetPosition(PAD, HEAD_H);
	Text.SetHTMLText(class'CoopPanelStyle'.static.Styled(S, 20, "FFFFFF"));
	ButtonY = HEAD_H + 8 + Count * LINE_HEIGHT;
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
		ButtonY += BUTTON_HEIGHT + 4;
	}
	Frame.SetSize(Width, ButtonY + 8);
	Head.SetHeaderWidth(Width - 2 * PAD);
	PlaceButtons();
	Clip.SetX(-Width - Margin);
	class'CoopMotion'.static.SlideIn(Clip);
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
