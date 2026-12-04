//---------------------------------------------------------------------------------------
//  FILE:    CoopWaitPanel.uc
//  PURPOSE: What this machine waits for (CoopStatusLine), in one box on CoopHUDScreen sized to its text: every map,
//           but not under the loading overlay. In a mission the box sits under the turn banner's column
//           (CoopTurnBannerPanel.BottomY) and holds the host's buttons that end a guest's wait (CoopDropWait):
//           Take over now (a drop wait) and Start without them (a launch wait). The box slides in and out
//           (CoopMotion), so it sits in an unanchored clip of this anchored holder.
//---------------------------------------------------------------------------------------
class CoopWaitPanel extends UIPanel;

const STATUS_Y = 330;         // off a mission
const MAX_WIDTH = 900;
const OFF_MISSION_WIDTH = 560; // off a mission the CO-OP PLAYERS panel starts 292 UI px right of the centre (x 1252 at
                               // 16:9); a box this wide ends 12 px short of it
const MIN_WIDTH = 420;        // room for both buttons
const CHAR_PX = 8;            // UI px per character of the font (size 20), rounded up
const TEXT_PAD = 48;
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
	AnchorTopCenter();
	SetY(STATUS_Y);
	Clip = Spawn(class'UIPanel', self).InitPanel('CoopWaitClip');
	Box = Spawn(class'UIBGBox', Clip);
	Box.InitBG('CoopWaitBox', 0, 0, MIN_WIDTH, 40, eUIState_Normal);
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
// there. In a mission the box goes under the turn banner's column, else at STATUS_Y.
simulated function Refresh()
{
	local string S;
	local CoopTurnBannerPanel Banner;

	S = class'CoopStatusLine'.static.Text();
	class'CoopStatusLine'.static.LogChange(S);
	if (class'CoopMissionLoading'.default.bActive && !class'CoopSession'.static.InTactical())
	{
		S = "";
	}
	Banner = CoopHUDScreen(Screen).TurnBanner;
	ShowLines(S, Banner != none ? Banner.BottomY() : STATUS_Y);
}

// The box's width for a text whose longest line has Chars characters; Y is the box's top. Off a mission (STATUS_Y) the box
// stays left of the player panel, and its lines wrap.
static function int WidthFor(int Chars, int Y)
{
	return Min(Clamp(Chars * CHAR_PX + TEXT_PAD, MIN_WIDTH, MAX_WIDTH), Y == STATUS_Y ? OFF_MISSION_WIDTH : MAX_WIDTH);
}

// The lines a text of Chars characters takes in a box Width wide.
static function int LinesFor(int Chars, int Width)
{
	return 1 + (Chars * CHAR_PX - 1) / (Width - TEXT_PAD);
}

// S: the lines to show, joined with "<br/>" ("" hides the box); Y: the UI y of the box's top.
simulated function ShowLines(string S, int Y)
{
	local array<string> Lines;
	local string Line, Key;
	local bool bTakeOver, bStart;
	local int Width, Count, Buttons, ButtonX;

	bTakeOver = S != "" && class'CoopDropWait'.static.ShowTakeOver();
	bStart = S != "" && class'CoopDropWait'.static.ShowStartWithout();
	Key = S $ "|" $ Y $ bTakeOver $ bStart;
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
		Width = Max(Width, WidthFor(Len(Line), Y));
	}
	foreach Lines(Line)
	{
		Count += LinesFor(Len(Line), Width);
	}
	Buttons = (bTakeOver ? 1 : 0) + (bStart ? 1 : 0);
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
	Clip.SetX(-Width / 2);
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
