//---------------------------------------------------------------------------------------
//  FILE:    CoopWaitPanel.uc
//  PURPOSE: What this machine waits for (CoopStatusLine), in one box on CoopHUDScreen sized to its text: every map,
//           but not under the loading overlay. The box docks at the right edge, under the widget the screen has
//           there: in a mission under the turn counter (CoopTurnCounter.BottomY), whose right margin it keeps; on the
//           Avenger and the menus under the co-op widget (CoopBatonPanel.BottomY), left of the comm link's portrait.
//           Nothing of it sits over the middle of the view. It holds the host's buttons that end a guest's wait
//           (CoopDropWait): Take over now (a drop wait) and Start without them (a launch wait). The box slides in and
//           out (CoopMotion), so it sits in an unanchored clip of this anchored holder.
//---------------------------------------------------------------------------------------
class CoopWaitPanel extends UIPanel;

const MAX_WIDTH = 470;        // a longer line wraps; the widest lines (the host's rejoin wait) take two or three
const MISSION_MARGIN = 10;    // from the screen's right edge in a mission: the turn counter's own margin
const GAP = 8;                // under the widget above
const CHAR_PX = 8;            // UI px per character of the font (size 20), rounded up
const TEXT_PAD = 48;
const BUTTON_PAD = 16;
const LINE_HEIGHT = 26;
const BUTTON_WIDTH = 190;
const BUTTON_HEIGHT = 34;

var UIPanel Clip;
var UIBGBox Box;
var UIText Text;
var UIButton TakeOverButton, StartButton;
var string Shown;

simulated function CoopWaitPanel InitWait()
{
	InitPanel('CoopWait');
	AnchorTopRight();
	Clip = Spawn(class'UIPanel', self).InitPanel('CoopWaitClip');
	Box = Spawn(class'UIBGBox', Clip);
	Box.InitBG('CoopWaitBox', 0, 0, MAX_WIDTH, 40, eUIState_Normal);
	Text = Spawn(class'UIText', Clip);
	Text.InitText('CoopWaitText', "");
	Text.SetY(7);
	TakeOverButton = Spawn(class'UIButton', Clip);
	TakeOverButton.InitButton('CoopTakeOverButton', "Take over now", OnTakeOverClicked);
	StartButton = Spawn(class'UIButton', Clip);
	StartButton.InitButton('CoopStartWithoutButton', "Start without them", OnStartWithoutClicked);
	Clip.Hide();
	return self;
}

// CoopHUDScreen's timer: what this machine waits for. Not under the loading overlay (CoopLoadingScreen), which says it
// there. In a mission the box goes under the turn counter, else under the co-op widget. The dock is read at each
// refresh: the comm link moves the counters, and the counter hides in an enemy turn.
simulated function Refresh()
{
	local string S;
	local bool bMission;

	S = class'CoopStatusLine'.static.Text();
	class'CoopStatusLine'.static.LogChange(S);
	if (class'CoopMissionLoading'.default.bActive && !class'CoopSession'.static.InTactical())
	{
		S = "";
	}
	bMission = class'CoopSession'.static.InTactical();
	ShowLines(S, (bMission ? class'CoopTurnCounter'.static.BottomY(self) : class'CoopBatonPanel'.static.BottomY(self)) + GAP,
		bMission ? MISSION_MARGIN : class'CoopBatonPanel'.const.EdgeGap);
}

// The box's width for a text whose longest line has Chars characters; a longer line wraps.
static function int WidthFor(int Chars)
{
	return Min(Chars * CHAR_PX + TEXT_PAD, MAX_WIDTH);
}

// The lines a text of Chars characters takes in a box Width wide.
static function int LinesFor(int Chars, int Width)
{
	return 1 + (Chars * CHAR_PX - 1) / (Width - TEXT_PAD);
}

// S: the lines to show, joined with "<br/>" ("" hides the box); Y: the UI y of the box's top; Margin: from the screen's
// right edge to the box's right end.
simulated function ShowLines(string S, int Y, int Margin)
{
	local array<string> Lines;
	local string Line, Key;
	local bool bTakeOver, bStart;
	local int Width, Count, Buttons, ButtonX;

	bTakeOver = S != "" && class'CoopDropWait'.static.ShowTakeOver();
	bStart = S != "" && class'CoopDropWait'.static.ShowStartWithout();
	Key = S $ "|" $ Y $ "|" $ Margin $ bTakeOver $ bStart;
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
	Buttons = (bTakeOver ? 1 : 0) + (bStart ? 1 : 0);
	ParseStringIntoArray(S, Lines, "<br/>", true);
	foreach Lines(Line)
	{
		Width = Max(Width, WidthFor(Len(Line)));
	}
	Width = Max(Width, Buttons * BUTTON_WIDTH + BUTTON_PAD);
	foreach Lines(Line)
	{
		Count += LinesFor(Len(Line), Width);
	}
	Text.SetWidth(Width);
	Text.SetHTMLText("<p align='CENTER'><font size='20' color='#FFFFFF'>" $ S $ "</font></p>");
	Box.SetSize(Width, 16 + Count * LINE_HEIGHT + (Buttons > 0 ? BUTTON_HEIGHT + 8 : 0));
	ButtonX = (Width - Buttons * BUTTON_WIDTH) / 2;
	TakeOverButton.SetVisible(bTakeOver);
	StartButton.SetVisible(bStart);
	if (bTakeOver)
	{
		TakeOverButton.SetPosition(ButtonX, 12 + Count * LINE_HEIGHT);
		ButtonX += BUTTON_WIDTH;
	}
	if (bStart)
	{
		StartButton.SetPosition(ButtonX, 12 + Count * LINE_HEIGHT);
	}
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
