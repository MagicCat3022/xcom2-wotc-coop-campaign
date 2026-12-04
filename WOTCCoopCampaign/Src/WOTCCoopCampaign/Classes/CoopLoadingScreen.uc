//---------------------------------------------------------------------------------------
//  FILE:    CoopLoadingScreen.uc
//  PURPOSE: The guest's "the host is launching a mission" screen (CoopMissionLoading has the state): the whole
//           screen dimmed black, so that the menu under it does not show, a framed panel (CoopPanelStyle) with its title
//           in a panel header, the mission's name, the three steps as the rows of a list (the game's row, with a tick
//           that is set once the step is done; the current step in cyan), a progress bar that always shows ((the step
//           - 1 + the share of the host's campaign that has arrived (CoopStatusLine.Fraction)) / 3), and the time
//           waited.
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
const BOX_Y = 315;
const BOX_W = 1080;
const BOX_H = 450;
const PAD = 40;             // the box's inset to the header, the list and the bar
const STOP_W = 180;
const STEPS_Y = 140;        // the step list's top, in the box
const TEXT_X = 240;         // the lines under the bar are 600 wide and centred, clear of the Stop button at the right
const TEXT_W = 600;

var UIPanel Fill;
var UIBGBox BG;
var UIX2PanelHeader Title;
var UIText Mission, Waited, NoAnswer, Hint;
var UIList Steps;
var array<CoopListRow> StepRows;
var array<string> StepShown;  // what each step row shows now: a row is set again only when it changes
var UIProgressBar Progress;   // how far the join has come: the step, and while the host's campaign arrives, its share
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
	Fill.SetAlpha(100);
	Fill.ProcessMouseEvents(OnFillMouse);    // takes the clicks (the menu under it is not for now); does not hide

	BG = class'CoopPanelStyle'.static.Frame(self, 'CoopLoadingBox', BOX_X, BOX_Y, BOX_W, BOX_H);
	Title = class'CoopPanelStyle'.static.Header(self, 'CoopLoadingTitle', class'CoopMissionLoading'.static.Title(), "", BOX_X + PAD, BOX_Y + 20, BOX_W - 2 * PAD);
	Mission = AddText('CoopLoadingMission', 88, BOX_X + PAD, BOX_W - 2 * PAD);
	Steps = class'CoopPanelStyle'.static.NewList(self, 'CoopLoadingSteps', BOX_X + PAD, BOX_Y + STEPS_Y, BOX_W - 2 * PAD, 3);
	for (i = 0; i < 3; i++)
	{
		StepRows.AddItem(class'CoopPanelStyle'.static.NewRow(Steps, name("CoopLoadingStep" $ (i + 1))));
		StepShown.AddItem("");
	}
	Progress = Spawn(class'UIProgressBar', self);
	Progress.bAnimateOnInit = false;
	Progress.InitProgressBar('CoopLoadingProgress', BOX_X + PAD, BOX_Y + STEPS_Y + 3 * class'CoopPanelStyle'.const.LIST_ROW_H + 20, BOX_W - 2 * PAD, 12);
	Waited = AddText('CoopLoadingWaited', 304, BOX_X + TEXT_X, TEXT_W);
	NoAnswer = AddText('CoopLoadingNoAnswer', 334, BOX_X + TEXT_X, TEXT_W);
	Hint = AddText('CoopLoadingHint', 398, BOX_X + TEXT_X, TEXT_W);

	StopButton = Spawn(class'UIButton', self);
	StopButton.bAnimateOnInit = false;
	StopButton.SetResizeToText(false);
	StopButton.InitButton('CoopLoadingStop', "", OnStopClicked);
	StopButton.SetWidth(STOP_W);
	StopButton.SetPosition(BOX_X + BOX_W - STOP_W - PAD, BOX_Y + 330);
	StopButton.Hide();

	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	`log("loading screen up: step" @ class'CoopMissionLoading'.default.Step $ ":"
		@ class'CoopMissionLoading'.static.StepText(class'CoopMissionLoading'.default.Step) @ "/"
		@ class'CoopMissionLoading'.static.Hint(),, 'CoopLoading');
}

simulated function UIText AddText(name TextName, float Y, float X, float W)
{
	local UIText T;

	T = Spawn(class'UIText', self);
	T.bAnimateOnInit = false;
	T.InitText(TextName, "");
	T.SetPosition(X, BOX_Y + Y);
	T.SetWidth(W);
	return T;
}

// A line of the screen: the game's body font, centred, at Size in HexColor; the title font when bTitle.
static function string Centered(string Text, int Size, string HexColor, optional bool bTitle)
{
	return class'CoopPanelStyle'.static.Styled(Text, Size, HexColor, bTitle, "CENTER");
}

simulated function Refresh()
{
	local string Line, Hex, P, Shown, Key;
	local float Fraction;
	local int i, Step, Seconds;
	local bool bDone;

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
		bDone = i < Step;
		Hex = "828282";
		if (bDone)
		{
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
			Line $= "...";
			Hex = "9ACBCB";
		}
		Shown = class'CoopPanelStyle'.static.Styled(Line, 20, Hex);
		Key = Shown $ (bDone ? "1" : "0");
		if (StepShown[i - 1] != Key)
		{
			StepShown[i - 1] = Key;
			StepRows[i - 1].ShowTick(Shown, bDone);
		}
		// a click on a tick toggles it: each refresh sets it back
		StepRows[i - 1].Checkbox.SetChecked(bDone, false);
	}
	Fraction = class'CoopStatusLine'.static.Fraction();
	Progress.Percent = FClamp((float(Step - 1) + FMax(Fraction, 0.0)) / 3.0, 0.0, 1.0);
	Progress.SetPercent(Progress.Percent);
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
