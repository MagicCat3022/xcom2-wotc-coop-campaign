//---------------------------------------------------------------------------------------
//  FILE:    CoopListRow.uc
//  PURPOSE: A row of a co-op dialog's list (CoopPanelStyle.NewList): the game's UIMechaListItem, which keeps the text it
//           shows, so that a screenshot's log can say what the row reads (CoopContentTests.LogDrawnControls). The game's
//           own row keeps the value text of a two-column row in Flash only.
//           A value row is a label at the left and a value at the right (ShowValue). A button row is a label and, at the
//           right, a button that runs a callback (ShowButton). A step row is a label and, at the
//           right, a check mark once the step is done (ShowStep): the code sets it, nothing the player does changes it.
//           The spinner row of UpdateDataSpinner needs nothing more.
//           The game's own tick box draws an X when it is ticked, and the game's script has no check art, so the
//           check is two bars of the game's pixel clip, rotated.
//---------------------------------------------------------------------------------------
class CoopListRow extends UIMechaListItem;

const CHECK_COLOUR = "53B45E";   // the done step's colour (CoopLoadingScreen)
const CHECK_ALPHA = 80;          // dimmed: a mark, not a control
const CHECK_THICKNESS = 3;

var string ShownValue;      // the value text of a value row, as given
var string ShownButton;     // the button text of a button row, as given
var bool bStepRow;          // a step row: ShowStep set it
var bool bStepDone;
var UIPanel CheckShort, CheckLong;   // the check's two strokes (named without "Coop": they are no box of their own)

// A label at the left, Value at the right. Both are Flash HTML.
simulated function ShowValue(string Label, string Value)
{
	ShownValue = Value;
	UpdateDataValue(Label, Value);
}

// A label at the left, a button reading ButtonText at the right; Clicked runs on its click.
simulated function ShowButton(string Label, string ButtonText, delegate<OnButtonClickedCallback> Clicked)
{
	ShownButton = ButtonText;
	UpdateDataButton(Label, ButtonText, Clicked);
}

// A label with a check mark at the right when bDone. The row has no value text.
simulated function ShowStep(string Label, bool bDone)
{
	bStepRow = true;
	bStepDone = bDone;
	ShownValue = "";
	UpdateDataValue(Label, "");
	Desc.SetWidth(Width - 60);      // a value row gives the label a short field; a step has no value, only the check at the right
	if (CheckShort == none)
	{
		CheckShort = Stroke('CheckShort', 8, 45, Width - 32, 17);
		CheckLong = Stroke('CheckLong', 16, -50, Width - 26, 24);
	}
	if (bDone)
	{
		CheckShort.Show();
		CheckLong.Show();
	}
	else
	{
		CheckShort.Hide();
		CheckLong.Hide();
	}
}

// One bar of the check: Length long, rotated Degrees (clockwise) about its top left corner, which is at X, Y of the row.
simulated function UIPanel Stroke(name StrokeName, int Length, int Degrees, float X, float Y)
{
	local UIPanel Bar;

	Bar = Spawn(class'UIPanel', self);
	Bar.bAnimateOnInit = false;
	Bar.bIsNavigable = false;
	Bar.InitPanel(StrokeName, class'UIUtilities_Controls'.const.MC_GenericPixel);
	Bar.SetSize(Length, CHECK_THICKNESS);
	Bar.SetRotationDegrees(Degrees);
	Bar.SetPosition(X, Y);
	Bar.SetColor(CHECK_COLOUR);
	Bar.SetAlpha(CHECK_ALPHA);
	return Bar;
}

// The row as a player reads it, tags and all: "label | value", "label < value >" for a spinner, "label [x]" or
// "label [ ]" for a step row.
simulated function string Describe()
{
	local string Label;

	Label = Desc != none ? Desc.htmlText : "";
	if (bStepRow)
	{
		return Label $ (bStepDone ? " [x]" : " [ ]");
	}
	if (ShownButton != "")
	{
		return Label $ " [" $ ShownButton $ "]";
	}
	switch (Type)
	{
	case EUILineItemType_Value:
		return Label $ " | " $ ShownValue;
	case EUILineItemType_Spinner:
		return Label $ " &lt; " $ Spinner.value $ " &gt;";
	}
	return Label;
}
