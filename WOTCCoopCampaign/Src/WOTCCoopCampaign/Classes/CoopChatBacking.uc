//---------------------------------------------------------------------------------------
//  FILE:    CoopChatBacking.uc
//  PURPOSE: The panel behind the chat window's lines and input row (CoopChat.SyncBacking). The window's own Flash
//           clip draws bare text and, with its row open, a background that is nearly clear: over the Avenger's rooms or
//           the mission's map the lines were hard to read, and the input field had no frame, caret or prompt. The
//           backing is a screen of its own in the 2D movie, under the modal movie the window is in (a screen loaded
//           after the window into the window's own movie would draw over its text, and the window's clip has no call
//           to move itself up).
//           One look, open or not: the game's framed see-through panel (CoopPanelStyle.Frame). It shows while lines are
//           on screen or the row is open, as big as they are (CoopChat.BackingRect), and hides with the window over the
//           game's own screens. With the row open it also draws the input field's frame under the window's text field
//           and a muted prompt in it while nothing is typed. A screen loaded into a movie, never pushed on the stack.
//---------------------------------------------------------------------------------------
class CoopChatBacking extends UIScreen;

const PROMPT_TEXT = "Type a message, Enter sends, Esc closes";
const PROMPT_COLOUR = "828282";   // the game's gray: 5.4:1 on the panel
const PROMPT_SIZE = 20;
const PROMPT_X = 18;              // the typed text starts at the window's field, 15 + the text field's own gutter
const PROMPT_Y = 494;             // the window's field is 24 high at y 496
const PROMPT_W = 360;             // inside the narrowest field (420 - 2 * 8 - 18)

var UIPanel Shade;                // the panel behind the lines
var UIPanel Field;                // the input field's frame
var UIText Prompt;
var bool bUp, bRowUp, bPromptUp;
var int PlacedX, PlacedY, PlacedW, PlacedH;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	Shade = class'CoopPanelStyle'.static.Frame(self, 'CoopChatBacking', 0, 0, 100, 100);
	Field = class'CoopPanelStyle'.static.Frame(self, 'CoopChatField', 0, class'CoopChat'.const.FIELD_TOP, 100, class'CoopChat'.const.FIELD_H);
	Prompt = Spawn(class'UIText', self);
	Prompt.bAnimateOnInit = false;
	Prompt.InitText('CoopChatPrompt');
	Prompt.SetPosition(PROMPT_X, PROMPT_Y);
	Prompt.SetWidth(PROMPT_W);
	Prompt.SetHTMLText(class'CoopPanelStyle'.static.Styled(PROMPT_TEXT, PROMPT_SIZE, PROMPT_COLOUR));
	Shade.Hide();
	Field.Hide();
	Prompt.Hide();
}

// Shows the panel at X, Y with the size W x H (UI units), or hides it; logs each change. bRow: the input row is open, so
// the field's frame shows, and the prompt with it unless bTyped (the field holds text).
function Place(bool bShow, int X, int Y, int W, int H, bool bRow, bool bTyped)
{
	if (!bShow)
	{
		if (bUp)
		{
			bUp = false;
			Shade.Hide();
			`log("chat backing hidden",, 'CoopChat');
		}
		ShowRow(false, false);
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
		Field.SetPosition(X + class'CoopChat'.const.FIELD_X, class'CoopChat'.const.FIELD_TOP);
		Field.SetSize(W - 2 * class'CoopChat'.const.FIELD_X, class'CoopChat'.const.FIELD_H);
		`log("chat backing" @ (bUp ? "now" : "shown") @ "at" @ X $ "," $ Y @ W $ "x" $ H,, 'CoopChat');
	}
	if (!bUp)
	{
		bUp = true;
		Shade.Show();
	}
	ShowRow(bRow, bRow && !bTyped);
}

// The field's frame and the prompt follow the row.
function ShowRow(bool bRow, bool bPrompt)
{
	if (bRow != bRowUp)
	{
		bRowUp = bRow;
		if (bRow)
		{
			Field.Show();
		}
		else
		{
			Field.Hide();
		}
		`log("chat field frame" @ (bRow ? "shown" : "hidden"),, 'CoopChat');
	}
	if (bPrompt != bPromptUp)
	{
		bPromptUp = bPrompt;
		if (bPrompt)
		{
			Prompt.Show();
		}
		else
		{
			Prompt.Hide();
		}
	}
}

defaultproperties
{
	InputState = eInputState_None;
	bAnimateOnInit = false;
	bHideOnLoseFocus = false;
	bShowDuringCinematic = true;
}
