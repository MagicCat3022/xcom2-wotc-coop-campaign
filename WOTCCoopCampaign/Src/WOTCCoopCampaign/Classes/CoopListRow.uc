//---------------------------------------------------------------------------------------
//  FILE:    CoopListRow.uc
//  PURPOSE: A row of a co-op dialog's list (CoopPanelStyle.NewList): the game's UIMechaListItem, which keeps the text it
//           shows, so that a screenshot's log can say what the row reads (CoopContentTests.LogDrawnControls). The game's
//           own row keeps the value text of a two-column row in Flash only.
//           A value row is a label at the left and a value at the right (ShowValue). A tick row is a label and a tick
//           box that only the code sets (ShowTick). The spinner row of UpdateDataSpinner needs nothing more.
//---------------------------------------------------------------------------------------
class CoopListRow extends UIMechaListItem;

var string ShownValue;      // the value text of a value row, as given

// A label at the left, Value at the right. Both are Flash HTML.
simulated function ShowValue(string Label, string Value)
{
	ShownValue = Value;
	UpdateDataValue(Label, Value);
}

// A label with a tick box at the right, ticked when bDone. Only the code changes the tick: a click on it does nothing.
simulated function ShowTick(string Label, bool bDone)
{
	UpdateDataCheckbox(Label, "", bDone);
	Checkbox.SetReadOnly(true);
}

// The row as a player reads it, tags and all: "label | value", "label < value >" for a spinner, "label [x]" or
// "label [ ]" for a tick row.
simulated function string Describe()
{
	local string Label;

	Label = Desc != none ? Desc.htmlText : "";
	switch (Type)
	{
	case EUILineItemType_Value:
		return Label $ " | " $ ShownValue;
	case EUILineItemType_Spinner:
		return Label $ " &lt; " $ Spinner.value $ " &gt;";
	case EUILineItemType_Checkbox:
		return Label $ (Checkbox.bChecked ? " [x]" : " [ ]");
	}
	return Label;
}
