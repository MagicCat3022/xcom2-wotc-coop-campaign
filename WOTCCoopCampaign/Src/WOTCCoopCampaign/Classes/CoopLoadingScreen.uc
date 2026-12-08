//---------------------------------------------------------------------------------------
//  FILE:    CoopLoadingScreen.uc
//  PURPOSE: The guest's loading screen for a launch, a return, a join and a host that left (CoopMissionLoading has the
//           state and the words): the whole screen dimmed black, so that the menu under it does not show. On a launch
//           and on the way back that is all of it but one line at the bottom, the step the guest is at, and the game's
//           drop-ship briefing draws above it (CoopMissionLoading.ShowBriefing: CoopBriefingStart, CoopBriefingEnd).
//           For a join and a host that left it has a framed
//           panel (CoopPanelStyle) with its title in a panel header, the mission's name, the three steps as the rows of
//           a read-only list (the game's row, with a drawn check at the right of a step that is done; the current step
//           in cyan), and a progress bar that moves only on real progress: (the step - 1 + the share of the host's
//           campaign that has arrived (CoopStatusLine.Fraction)) / 3. As the game's own loading screens, it shows no
//           time waited, no attempt count and no data size.
//           The same screen says that the host left (the guest reconnects until it connects or its player presses
//           Stop waiting; no time limit), and shows a guest that joins from the main menu its join. A join has a Cancel
//           button; a wait for a host that left, and a launch or a return after 2 minutes or with a host that stopped
//           answering, a Stop waiting button (CoopLink.GuestStop). The button is at the bottom right, the hint at its
//           left; the host's warning (or its movie or load) shows under the bar, and the box is taller only while it
//           does. A mission name that wraps to more lines pushes the steps and everything under them down by the
//           height of the extra lines (the field's own text height, as Flash lays it out), and the box grows with it.
//           Its dimmed backdrop takes the mouse, so the menu under it is not clicked by mistake (OnFillMouse).
//           Closes itself when the loading is done.
//           Loaded into the modal movie, or the 2D movie without one (CoopMissionLoading.Show), not on the screen stack.
//           It shows whole in its first frame, with no fade-in: on a mission map the game's loading movie can end
//           0.2 s after the screen loads under it, and the screen comes again on each map of the way. Under a loading
//           movie it sends its panels to Flash itself (SendUnderMovie), and on a mission map the load waits for it to be
//           up before it stops its loading movie (CoopMissionLoading.HoldLoadingMovie).
//---------------------------------------------------------------------------------------
class CoopLoadingScreen extends UIScreen;

const BOX_X = 570;
const BOX_Y = 335;
const BOX_W = 780;
const BOX_H = 380;          // with a one-line mission name and no line from the host
const MISSION_H = 41;       // the one-line mission name's height (37 for its line and 4 of gutter)
const NOANSWER_H = 56;      // the host's line adds this for one line
const NOANSWER_ONE_H = 30;  // the one-line host's line's height
const PAD = 40;             // the box's inset to the header, the list and the bar
const STOP_W = 180;
const MISSION_Y = 88;        // the mission name's top, in the box
const STEPS_Y = 140;        // the step list's top, in the box
const NOANSWER_Y = 304;     // the host's line, under the bar
const HINT_Y = 310;         // the hint and the button, in the box, with no host's line
const HINT_W = 480;         // the hint's room at the left of the button
const TRIP_Y = 1032;        // a launch's and a return's step line, under the drop-ship briefing's frame (it ends near 1010)
const TRIP_W = 1200;
const TRIP_STOP_X = 40;     // their button at the bottom left: the game's load animation is at the bottom right

var UIPanel Fill;
var UIBGBox BG;
var UIX2PanelHeader Title;
var UIText Mission, NoAnswer, Hint;
var UIList Steps;
var array<CoopListRow> StepRows;
var array<string> StepShown;  // what each step row shows now: a row is set again only when it changes
var UIProgressBar Progress;   // how far the join has come: the step, and while the host's campaign arrives, its share
var UIButton StopButton;
var int Tick;
var int ShotStep;   // the step of the last test screenshot (bLoadingTestShots)
var int StepSeenAt; // Tick when the current step was first drawn
var int LastStep;
var float LastPercent;    // the bar never goes back within a step
var int ShownExtra;       // the height the host's line adds to the box now
var int MissionExtra;     // the height a mission name of 2 lines or more adds
var int LaidMission, LaidExtra;   // what Relayout has applied
var bool bReplaced; // taken down to be pushed again on top (CoopMissionLoading.Show)
var float LoadedAt; // WorldInfo.RealTimeSeconds when it loaded
var float HeldAt; // WorldInfo.RealTimeSeconds when the mission map's load began to wait for it (CoopMissionLoading.HoldLoadingMovie)
var bool bMovieHeld; // the mission map's load has waited for it before stopping its loading movie
var UIScreen Briefing;   // this map's drop-ship briefing of a launch or a return (CoopMissionLoading.ShowBriefing)
var UIText TripLine;     // a launch's and a return's one line: the step, or the warning (CoopMissionLoading.Briefs)
var int TripLaid;        // the layout drawn: -1 none yet, 0 the box, 1 a launch's or a return's line (LayTrip)

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local int i;

	super.InitScreen(InitController, InitMovie, InitName);
	LoadedAt = WorldInfo.RealTimeSeconds;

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
	Mission = AddText('CoopLoadingMission', MISSION_Y, BOX_X + PAD, BOX_W - 2 * PAD);
	Steps = class'CoopPanelStyle'.static.NewList(self, 'CoopLoadingSteps', BOX_X + PAD, BOX_Y + STEPS_Y, BOX_W - 2 * PAD, 3);
	Steps.DisableMouseHit();      // the steps are information: no hover, no click
	for (i = 0; i < 3; i++)
	{
		StepRows.AddItem(class'CoopPanelStyle'.static.NewRow(Steps, name("CoopLoadingStep" $ (i + 1))));
		StepShown.AddItem("");
	}
	Progress = Spawn(class'UIProgressBar', self);
	Progress.bAnimateOnInit = false;
	Progress.InitProgressBar('CoopLoadingProgress', BOX_X + PAD, BOX_Y + STEPS_Y + 3 * class'CoopPanelStyle'.const.LIST_ROW_H + 20, BOX_W - 2 * PAD, 12);
	NoAnswer = AddText('CoopLoadingNoAnswer', NOANSWER_Y, BOX_X + PAD, BOX_W - 2 * PAD);
	Hint = AddText('CoopLoadingHint', HINT_Y, BOX_X + PAD, HINT_W);
	TripLine = AddText('CoopLoadingTripLine', TRIP_Y - BOX_Y, (class'UIMovie'.default.UI_RES_X - TRIP_W) / 2, TRIP_W);
	TripLine.Hide();

	StopButton = Spawn(class'UIButton', self);
	StopButton.bAnimateOnInit = false;
	StopButton.SetResizeToText(false);
	StopButton.InitButton('CoopLoadingStop', "", OnStopClicked);
	StopButton.SetWidth(STOP_W);
	StopButton.SetPosition(BOX_X + BOX_W - STOP_W - PAD, BOX_Y + HINT_Y);
	StopButton.Hide();

	TripLaid = -1;
	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	`log("loading screen up: step" @ class'CoopMissionLoading'.default.Step $ ":"
		@ class'CoopMissionLoading'.static.StepText(class'CoopMissionLoading'.default.Step) @ "/"
		@ class'CoopMissionLoading'.static.Hint(),, 'CoopLoading');
}

// The panels of this screen whose Flash clip has not come yet (OnInit), itself included: 0 when it draws. A screen
// holds every panel made under it, itself included (UIPanel.InitPanel). Names has the first few of them.
simulated function int PanelsDown(out string Names)
{
	local UIPanel Child;
	local int Down;

	Names = "";
	if (!bIsInited)
	{
		Down = 1;
		Names = string(MCName);
	}
	foreach ChildPanels(Child)
	{
		if (Child != none && Child != self && !Child.bIsInited)
		{
			if (++Down <= 5)
			{
				Names $= (Names == "" ? "" : ", ") $ Child.MCName;
			}
		}
	}
	return Down;
}

// Under a loading movie the game draws no frame, so its UI tick, which sends each movie's queued commands to Flash
// (XComPresentationLayerBase.PreRender: UIUpdate, UIMovie.ProcessQueuedCommands), does not run either. This screen's
// own clip comes up (UIMovie.LoadScreen invokes Flash at once), but each of its panels is a queued command, so their
// clips waited for the movie's end: 2 s under the movie left the screen not up (run
// 20261207-153759-test_mission-xdcekq3m), and the movie's end came 0.15 s after it loaded in run
// 20261207-131700-test_mission-hduwi0zl, whose map showed black for 0.05 s before it drew. CoopMissionLoading.Show
// calls this each frame: it sends the queue while a loading movie plays and a panel is not up, as UIArmory sends its
// own at once.
simulated function SendUnderMovie()
{
	local string Names;

	if (Movie != none && Movie.bIsInited && class'XComEngine'.static.IsLoadingMoviePlaying() && PanelsDown(Names) > 0)
	{
		Movie.ProcessQueuedCommands();
	}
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
	local int i, Step;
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
	LayTrip(class'CoopMissionLoading'.static.Briefs());
	if (Tick % 10 == 1)
	{
		`log("loading screen: visible=" $ bIsVisible @ "inited=" $ bIsInited @ "movieVisible=" $ Movie.bIsVisible
			@ "cinematic=" $ (Movie.Stack != none && Movie.Stack.bCinematicMode) @ "alpha=" $ Alpha @ "map=" $ WorldInfo.GetMapName(),, 'CoopLoading');
	}
	// each refresh: the host's launch or return (CoopMissionLoading.Begin) can follow a join or the host leaving
	class'CoopPanelStyle'.static.SetHeaderText(Title, class'CoopMissionLoading'.static.Title(), "");
	Mission.SetHTMLText(Centered(class'CoopMissionLoading'.static.Subtitle(), 28, "FFFFFF", true));
	Hint.SetHTMLText(class'CoopPanelStyle'.static.Styled(class'CoopMissionLoading'.static.Hint(), 18, "828282"));
	// the warning when there is one, else the host's movie or load (CoopHeartbeat): the guest can be connected while
	// the host plays the movie that follows a mission
	P = class'CoopMissionLoading'.static.NoAnswerLine();
	if (P == "")
	{
		P = class'CoopHeartbeat'.static.Line();
		NoAnswer.SetHTMLText(P == "" ? "" : Centered(P, 20, "BFBFBF", false));
	}
	else
	{
		NoAnswer.SetHTMLText(Centered(P, 20, class'UIUtilities_Colors'.const.WARNING_HTML_COLOR, false));
	}
	if (TripLaid == 1)
	{
		// the warning when there is one, else the host's movie or load, else the step
		TripLine.SetHTMLText(P != "" ? NoAnswer.HtmlText
			: Centered(class'CoopMissionLoading'.static.StepText(class'CoopMissionLoading'.default.Step) $ "...", 20, "9ACBCB", false));
	}
	// Flash lays a text out when its queued call runs, and under a loading movie the queue waits for the movie's end:
	// send it first, so the heights read are those of this refresh's texts. A height read before it was the last text's:
	// a two-line mission name drew over the step list until the next refresh (gallery run
	// 20261207-213407-test_gallery[modals]-vu_uvfof).
	Movie.ProcessQueuedCommands();
	MissionExtra = TextExtra(TextHeightOf(Mission), MISSION_H);
	ShownExtra = P == "" ? 0 : NOANSWER_H + TextExtra(TextHeightOf(NoAnswer), NOANSWER_ONE_H);
	Relayout();
	Movie.ProcessQueuedCommands();    // the moves too, under a loading movie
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
			// "..." always: dots that count up each second read as a period in a still image ("Loading the Avenger.")
			Line $= "...";
			Hex = "9ACBCB";
		}
		Shown = class'CoopPanelStyle'.static.Styled(Line, 20, Hex);
		Key = Shown $ (bDone ? "1" : "0");
		if (StepShown[i - 1] != Key)
		{
			StepShown[i - 1] = Key;
			StepRows[i - 1].ShowStep(Shown, bDone);
		}
	}
	if (Step != LastStep)
	{
		LastStep = Step;
		StepSeenAt = Tick;
		LastPercent = 0.0;
	}
	// the bar fills with the steps done and the share of the host's campaign that has arrived; it never goes back
	// within a step
	Fraction = FMax(class'CoopStatusLine'.static.Fraction(), 0.0);
	LastPercent = FMax(LastPercent, FClamp((float(Step - 1) + Fraction) / 3.0, 0.0, 1.0));
	Progress.Percent = LastPercent;
	Progress.SetPercent(Progress.Percent);
	// after the screen's first 3 s and a second on the step
	if (class'CoopMissionLoading'.default.bLoadingTestShots && Step != ShotStep && Tick >= 6 && Tick - StepSeenAt >= 2)
	{
		ShotStep = Step;
		`log("loading screen test shot: step" @ Step @ "map" @ WorldInfo.GetMapName(),, 'CoopLoading');
		PC.ConsoleCommand("shot");
	}
}

// The height a text of TextHeight (its field's own, with the gutter) adds to a box laid out for one line of OneLine.
static function int TextExtra(float TextHeight, int OneLine)
{
	return TextHeight <= 0.0 ? 0 : Max(0, int(TextHeight) + 4 - OneLine);
}

// A text's height as Flash laid it out (the field's textHeight, as CoopContentTests logs it): 0 before it has any.
simulated function float TextHeightOf(UIText T)
{
	return Movie.GetVariableNumber(string(T.MCPath) $ ".text.textHeight");
}

// Everything under the mission name goes down by MissionExtra, the hint and the button by the host's line too, and the
// box is as much taller. Done when either changes. A launch's and a return's button stays at the bottom (LayTrip).
simulated function Relayout()
{
	if (MissionExtra == LaidMission && ShownExtra == LaidExtra)
	{
		return;
	}
	LaidMission = MissionExtra;
	LaidExtra = ShownExtra;
	BG.SetSize(BOX_W, BOX_H + MissionExtra + ShownExtra);
	Steps.SetY(BOX_Y + STEPS_Y + MissionExtra);
	Progress.SetY(BOX_Y + STEPS_Y + 3 * class'CoopPanelStyle'.const.LIST_ROW_H + 20 + MissionExtra);
	NoAnswer.SetY(BOX_Y + NOANSWER_Y + MissionExtra);
	Hint.SetY(BOX_Y + HINT_Y + MissionExtra + ShownExtra);
	if (TripLaid != 1)
	{
		StopButton.SetY(BOX_Y + HINT_Y + MissionExtra + ShownExtra);
	}
}

// A launch and the way back (bTrip): the black backdrop, the step line and the button at the bottom left, under and
// beside the drop-ship briefing; else the box. Done when it changes: a launch can follow a join or the host leaving.
simulated function LayTrip(bool bTrip)
{
	if (TripLaid == (bTrip ? 1 : 0))
	{
		return;
	}
	TripLaid = bTrip ? 1 : 0;
	BG.SetVisible(!bTrip);
	Title.SetVisible(!bTrip);
	Mission.SetVisible(!bTrip);
	Steps.SetVisible(!bTrip);
	Progress.SetVisible(!bTrip);
	NoAnswer.SetVisible(!bTrip);
	Hint.SetVisible(!bTrip);
	TripLine.SetVisible(bTrip);
	if (bTrip)
	{
		StopButton.SetPosition(TRIP_STOP_X, TRIP_Y - 6);
	}
	else
	{
		StopButton.SetX(BOX_X + BOX_W - STOP_W - PAD);
		LaidMission = -1;    // Relayout puts the button back under the box's texts
	}
	`log("loading screen: laid out as" @ (bTrip ? "the backdrop of the drop-ship briefing" : "the box"),, 'CoopLoading');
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
