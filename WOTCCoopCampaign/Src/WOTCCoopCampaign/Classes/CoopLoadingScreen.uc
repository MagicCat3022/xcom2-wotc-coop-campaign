//---------------------------------------------------------------------------------------
//  FILE:    CoopLoadingScreen.uc
//  PURPOSE: The guest's "the host is launching a mission" screen (CoopMissionLoading has the state): the whole
//           screen dimmed, a framed panel (CoopPanelStyle) with its title in a panel header, the mission's name, the
//           three steps in shaded rows with the current one marked, a bar for the campaign that arrives (CoopStatusLine.
//           Fraction), and the time waited.
//           The way back from a mission names the result (CoopMissionReport).
//           The same screen says that the host left, and how long the guest keeps reconnecting, and shows a guest
//           that joins from the main menu its connection attempt and how much of the campaign has arrived. A join
//           has a Cancel button; a wait for a host that left, and a launch or a return after 2 minutes, a Stop waiting
//           button (CoopLink.GuestStop).
//           Its dimmed backdrop takes the mouse, so the menu under it is not clicked by mistake (OnFillMouse).
//           Closes itself when the loading is done.
//           Loaded into the modal movie, or the 2D movie without one (CoopMissionLoading.Show), not on the screen stack.
//           It shows whole in its first frame, with no fade-in: on a mission map the game's loading movie can end
//           0.2 s after the screen loads under it, and the screen comes again on each map of the way.
//---------------------------------------------------------------------------------------
class CoopLoadingScreen extends UIScreen;

const BOX_X = 420;
const BOX_Y = 300;
const BOX_W = 1080;
const BOX_H = 500;
const STOP_W = 220;
const STEPS_Y = 160;        // the first step row's top, in the box
const STEP_ROW_H = 44;
const BAR_W = 700;

var UIPanel Fill;
var UIBGBox BG;
var UIX2PanelHeader Title;
var UIText Mission, Waited, NoAnswer, Hint;
var array<UIText> StepRows;
var UIProgressBar Progress;   // how much of the campaign has arrived, while the host's campaign comes in
var UIButton StopButton;
var int Tick;
var int ShotStep;   // the step of the last test screenshot (bLoadingTestShots)
var int StepSeenAt; // Tick when the current step was first drawn
var int LastStep;
var bool bReplaced; // taken down to be pushed again on top (CoopMissionLoading.Show)

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local int i;

	super.InitScreen(InitController, InitMovie, InitName);

	Fill = Spawn(class'UIPanel', self);
	Fill.bAnimateOnInit = false;
	Fill.InitPanel('CoopLoadingFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(88);
	Fill.ProcessMouseEvents(OnFillMouse);    // takes the clicks (the menu under it is not for now); does not hide

	BG = class'CoopPanelStyle'.static.Frame(self, 'CoopLoadingBox', BOX_X, BOX_Y, BOX_W, BOX_H);
	Title = class'CoopPanelStyle'.static.Header(self, 'CoopLoadingTitle', class'CoopMissionLoading'.static.Title(), "", BOX_X + 40, BOX_Y + 20, BOX_W - 80);
	Mission = AddText('CoopLoadingMission', 100);
	for (i = 0; i < 3; i++)
	{
		if (i % 2 == 0)
		{
			class'CoopPanelStyle'.static.ShadeRow(self, name("CoopLoadingShade" $ i), BOX_X + 40, BOX_Y + STEPS_Y + i * STEP_ROW_H, BOX_W - 80, STEP_ROW_H);
		}
		StepRows.AddItem(AddText(name("CoopLoadingStep" $ (i + 1)), STEPS_Y + i * STEP_ROW_H + 7));
	}
	Progress = Spawn(class'UIProgressBar', self);
	Progress.bAnimateOnInit = false;
	Progress.InitProgressBar('CoopLoadingProgress', BOX_X + (BOX_W - BAR_W) / 2, BOX_Y + 304, BAR_W, 12);
	Progress.Hide();
	Waited = AddText('CoopLoadingWaited', 326);
	NoAnswer = AddText('CoopLoadingNoAnswer', 360);
	Hint = AddText('CoopLoadingHint', 402);

	StopButton = Spawn(class'UIButton', self);
	StopButton.bAnimateOnInit = false;
	StopButton.SetResizeToText(false);
	StopButton.InitButton('CoopLoadingStop', "", OnStopClicked);
	StopButton.SetWidth(STOP_W);
	StopButton.SetPosition(BOX_X + BOX_W - STOP_W - 30, BOX_Y + BOX_H - 60);
	StopButton.Hide();

	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	`log("loading screen up: step" @ class'CoopMissionLoading'.default.Step $ ":"
		@ class'CoopMissionLoading'.static.StepText(class'CoopMissionLoading'.default.Step) @ "/"
		@ class'CoopMissionLoading'.static.Hint(),, 'CoopLoading');
}

simulated function UIText AddText(name TextName, float Y)
{
	local UIText T;

	T = Spawn(class'UIText', self);
	T.bAnimateOnInit = false;
	T.InitText(TextName, "");
	T.SetPosition(BOX_X, BOX_Y + Y);
	T.SetWidth(BOX_W);
	return T;
}

// A line of the screen: the game's body font, centred, at Size in HexColor; the title font when bTitle.
static function string Centered(string Text, int Size, string HexColor, optional bool bTitle)
{
	return class'CoopPanelStyle'.static.Styled(Text, Size, HexColor, bTitle, "CENTER");
}

simulated function Refresh()
{
	local string Line, Hex, P;
	local float Fraction;
	local int i, Step, Seconds;

	if (bReplaced)
	{
		ClearTimer(nameof(Refresh));
		return;
	}
	if (!class'CoopMissionLoading'.default.bActive)
	{
		ClearTimer(nameof(Refresh));
		`log("loading screen closed: the guest is in the mission or stopped waiting",, 'CoopLoading');
		// through the movie: UIPanel.Remove takes a loaded screen out of script only, and its clip stays drawn over
		// everything under the modal movie (a refused join's dialog on the main menu)
		Movie.RemoveScreen(self);
		return;
	}
	Tick++;
	if (Tick % 10 == 1)
	{
		`log("loading screen: visible=" $ bIsVisible @ "inited=" $ bIsInited @ "movieVisible=" $ Movie.bIsVisible
			@ "cinematic=" $ (Movie.Stack != none && Movie.Stack.bCinematicMode) @ "alpha=" $ Alpha @ "map=" $ WorldInfo.GetMapName(),, 'CoopLoading');
	}
	// each refresh: the host's launch or return (CoopMissionLoading.Begin) can follow a join or the host leaving
	class'CoopPanelStyle'.static.SetHeaderText(Title, class'CoopMissionLoading'.static.Title(), "");
	Mission.SetHTMLText(Centered(class'CoopMissionLoading'.static.Subtitle(), 28, "FFFFFF", true));
	Hint.SetHTMLText(Centered(class'CoopMissionLoading'.static.Hint(), 18, "828282", false));
	// the warning when there is one, else the host's movie or load (CoopHeartbeat): the guest can be connected while
	// the host plays the movie that follows a mission
	P = class'CoopMissionLoading'.static.NoAnswerLine();
	NoAnswer.SetHTMLText(P != "" ? Centered(P, 20, class'UIUtilities_Colors'.const.WARNING_HTML_COLOR, false)
		: Centered(class'CoopHeartbeat'.static.Line(), 20, "BFBFBF", false));
	P = class'CoopMissionLoading'.static.StopLabel();
	if (P == "")
	{
		StopButton.Hide();
	}
	else
	{
		StopButton.SetText(P);
		StopButton.Show();
	}
	Step = class'CoopMissionLoading'.default.Step;
	for (i = 1; i <= 3; i++)
	{
		Line = class'CoopMissionLoading'.static.StepText(i);
		Hex = "828282";
		if (i < Step)
		{
			Line = "DONE  " $ Line;
			Hex = "53B45E";
		}
		else if (i == Step)
		{
			if (i == class'CoopMissionLoading'.const.STEP_BUILDING && class'CoopMissionLoading'.default.Attempts > 1)
			{
				Line $= (class'CoopMissionLoading'.default.bJoin ? " (attempt" : " (reconnect attempt")
					@ class'CoopMissionLoading'.default.Attempts $ ")";
			}
			if (i == class'CoopMissionLoading'.const.STEP_JOINING)
			{
				P = class'CoopStatusLine'.static.Progress();
				if (P != "")
				{
					Line $= " (" $ P $ ")";
				}
			}
			// "..." always: dots that count up each second read as a period in a still image ("Loading the Avenger.")
			Line = "&gt;  " $ Line $ "...";
			Hex = "9ACBCB";
		}
		StepRows[i - 1].SetHTMLText(Centered(Line, 22, Hex, i == Step));
	}
	Fraction = class'CoopStatusLine'.static.Fraction();
	if (Fraction < 0)
	{
		Progress.Hide();
	}
	else
	{
		Progress.SetPercent(Fraction);
		Progress.Show();
	}
	if (Step != LastStep)
	{
		LastStep = Step;
		StepSeenAt = Tick;
	}
	// after the screen's first 3 s and a second on the step
	if (class'CoopMissionLoading'.default.bLoadingTestShots && Step != ShotStep && Tick >= 6 && Tick - StepSeenAt >= 2)
	{
		ShotStep = Step;
		`log("loading screen test shot: step" @ Step @ "map" @ WorldInfo.GetMapName(),, 'CoopLoading');
		PC.ConsoleCommand("shot");
	}
	if ((class'CoopMissionLoading'.default.bHostLeft || class'CoopMissionLoading'.default.bJoin) && class'CoopLink'.default.bReconnecting)
	{
		Waited.SetHTMLText(Centered("Your game stops trying in" @ class'CoopDropWait'.static.MinSec(class'CoopLink'.static.ReconnectLeft()) $ ".",
			20, "BFBFBF", false));
		return;
	}
	Seconds = class'CoopMissionLoading'.static.ElapsedSeconds();
	Waited.SetHTMLText(Centered("Waiting " $ (Seconds / 60) $ ":" $ (Seconds % 60 < 10 ? "0" : "") $ (Seconds % 60), 20, "BFBFBF", false));
}

// Clicks are swallowed, not used to hide it: hidden on the main menu a guest returns to, nothing was left on screen
// (that menu shows no UI of its own then) and the game looked frozen (two-PC play test 2026-11-19). The button stops
// the wait instead.
simulated function OnFillMouse(UIPanel Panel, int Cmd)
{
}

// The stop runs after the click: it removes this screen, the button included, and the button's click handling goes on
// after this call.
simulated function OnStopClicked(UIButton Button)
{
	`log("loading screen:" @ Button.Text @ "pressed",, 'CoopLoading');
	Button.Hide();
	SetTimer(0.05f, false, nameof(StopNow));
}

simulated function StopNow()
{
	class'CoopLink'.static.GuestStop(class'CoopMissionLoading'.default.bJoin ? "the player cancelled the join"
		: "the player stopped waiting for the host");
}

defaultproperties
{
	InputState = eInputState_None;
	bAnimateOnInit = false;
	bHideOnLoseFocus = false;
	// the main menu after a guest leaves the Avenger plays the shell's intro cinematic: the stack is in cinematic
	// mode and every screen without this hides (UIScreen.Show); the game's red screens set it too
	bShowDuringCinematic = true;
}
