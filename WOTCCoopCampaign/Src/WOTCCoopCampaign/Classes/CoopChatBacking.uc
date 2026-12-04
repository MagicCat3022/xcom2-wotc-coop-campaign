//---------------------------------------------------------------------------------------
//  FILE:    CoopChatBacking.uc
//  PURPOSE: The dark panel behind the chat window's lines and input row (CoopChat.SyncBacking). The window's own Flash
//           clip draws bare text and, with its row open, a background that is nearly clear: over the Avenger's rooms or
//           the mission's map the lines were hard to read. The backing is a screen of its own in the window's movie,
//           loaded before the window is raised to the top depth (CoopChat.Raise), so it draws under the text; a child
//           panel of the window could not sit under the window's own clip.
//           It shows while lines are on screen or the row is open, as tall as they are (CoopChat.BackingRect), and hides
//           with the window over the game's own screens. A screen loaded into a movie, never pushed on the stack.
//---------------------------------------------------------------------------------------
class CoopChatBacking extends UIScreen;

const SHADE_ALPHA = 80;     // 0-100: the Avenger's rooms and the mission's map show through a little

var UIPanel Shade;
var bool bUp;
var int PlacedX, PlacedY, PlacedW, PlacedH;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	Shade = Spawn(class'UIPanel', self);
	Shade.bAnimateOnInit = false;
	Shade.bProcessesMouseEvents = false;    // the window's toggles under the corner take the clicks
	Shade.InitPanel('CoopChatBacking', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Shade.SetColor("000000");
	Shade.SetAlpha(SHADE_ALPHA);
	Shade.Hide();
}

// Behind the chat window, whose clip was loaded first: the window is raised again once this clip exists.
simulated function OnInit()
{
	super.OnInit();
	class'CoopChat'.static.Raise();
}

// Shows the panel at X, Y with the size W x H (UI units), or hides it; logs each change.
function Place(bool bShow, int X, int Y, int W, int H)
{
	if (!bShow)
	{
		if (bUp)
		{
			bUp = false;
			Shade.Hide();
			`log("chat backing hidden",, 'CoopChat');
		}
		return;
	}
	if (!bUp || X != PlacedX || Y != PlacedY || W != PlacedW || H != PlacedH)
	{
		PlacedX = X;
		PlacedY = Y;
		PlacedW = W;
		PlacedH = H;
		Shade.SetPosition(X, Y);
		Shade.SetSize(W, H);
		`log("chat backing" @ (bUp ? "now" : "shown") @ "at" @ X $ "," $ Y @ W $ "x" $ H,, 'CoopChat');
	}
	if (!bUp)
	{
		bUp = true;
		Shade.Show();
	}
}

defaultproperties
{
	InputState = eInputState_None;
	bAnimateOnInit = false;
	bHideOnLoseFocus = false;
	bShowDuringCinematic = true;
}
