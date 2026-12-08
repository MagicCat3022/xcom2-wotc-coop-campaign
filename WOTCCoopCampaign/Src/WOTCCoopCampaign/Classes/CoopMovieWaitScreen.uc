//---------------------------------------------------------------------------------------
//  FILE:    CoopMovieWaitScreen.uc
//  PURPOSE: A player whose story movie ended (its end or the player's skip) while others still watch it waits here
//           (CoopSharedMovie): the screen stays black, as at the movie's end, with one line at the bottom that names
//           who still watches ("Ann is still watching the cutscene."). It takes every key and click, so nothing of the
//           game under it moves on before the movie is over on every machine; CoopSharedMovie removes it then.
//---------------------------------------------------------------------------------------
class CoopMovieWaitScreen extends UIScreen;

const LINE_Y = 960;
const LINE_H = 40;
const LINE_SIZE = 26;

var UIPanel Fill;
var UIText Line;
var string Shown;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);

	Fill = Spawn(class'UIPanel', self);
	Fill.bAnimateOnInit = false;
	Fill.InitPanel('CoopMovieWaitFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(100);
	Fill.ProcessMouseEvents(OnFillMouse);

	Line = Spawn(class'UIText', self);
	Line.bAnimateOnInit = false;
	Line.InitText('CoopMovieWaitText', "");
	Line.SetPosition(0, LINE_Y);
	Line.SetSize(class'UIMovie'.default.UI_RES_X, LINE_H);

	Refresh();
	SetTimer(0.25f, true, nameof(Refresh));
}

simulated function Refresh()
{
	local string Text;

	Text = class'CoopSharedMovie'.static.WaitLine();
	if (Text == Shown)
	{
		return;
	}
	Shown = Text;
	Line.SetHtmlText(class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Text), LINE_SIZE,
		class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR, false, "CENTER"));
}

simulated function OnFillMouse(UIPanel Panel, int Cmd)
{
}

// every key waits with the player: the game under the screen does not move on
simulated function bool OnUnrealCommand(int Cmd, int Arg)
{
	return true;
}

defaultproperties
{
	InputState = eInputState_Consume
	bConsumeMouseEvents = true
	bHideOnLoseFocus = false
}
