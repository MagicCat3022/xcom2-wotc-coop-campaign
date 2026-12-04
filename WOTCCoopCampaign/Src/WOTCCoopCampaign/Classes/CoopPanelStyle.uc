//---------------------------------------------------------------------------------------
//  FILE:    CoopPanelStyle.uc
//  PURPOSE: The look of the mod's dialogs (CoopHostScreen, CoopJoinScreen, CoopDebriefScreen, CoopLoadingScreen,
//           CoopModsScreen) in the game's own parts, as UIArmory_Implants and UIMPShell_CustomGameCreateMenu use them:
//           the framed panel (a UIBGBox of MC_X2Background, its LibID set before InitBG), the panel header
//           (UIX2PanelHeader, then SetHeaderWidth), shaded rows (MC_X2BackgroundShading) for the dialogs that list
//           rows, lists of the game's two-column rows (UIMechaListItem, here CoopListRow) and the game's title and body
//           fonts (UIUtilities_Text.AddFontInfo).
//---------------------------------------------------------------------------------------
class CoopPanelStyle extends Object;

const ROW_SHADE_ALPHA = 60;     // the shading's strength, 0 to 100
const LIST_ROW_PAD = 2;         // the units between two list rows
const LIST_ROW_H = 40;          // a list row's pitch: the game's row (38) and LIST_ROW_PAD
const MOD_NAME_COLOUR = "FF5A5A";   // a mod's name: a lighter red than the game's (#BF1E2E, 3.4:1 on the panel), 6.9:1
const LABEL_COLOUR = "9ACBCB";      // a section label: the header's cyan
const NOTE_COLOUR = "8A8A8A";       // small print: a hash, an age, a footnote (5.9:1 on the panel)

// A framed panel of Owner at X, Y.
static function UIBGBox Frame(UIPanel Owner, name FrameName, float X, float Y, float W, float H)
{
	local UIBGBox Box;

	Box = Owner.Spawn(class'UIBGBox', Owner);
	Box.bAnimateOnInit = false;
	Box.LibID = class'UIUtilities_Controls'.const.MC_X2Background;
	Box.InitBG(FrameName, X, Y, W, H);
	return Box;
}

// The panel's header: Title in the title font with the game's hatched bar to its right, Label under it.
static function UIX2PanelHeader Header(UIPanel Owner, name HeaderName, string Title, string Label, float X, float Y, float W)
{
	local UIX2PanelHeader Head;

	Head = Owner.Spawn(class'UIX2PanelHeader', Owner);
	Head.bAnimateOnInit = false;
	Head.InitPanelHeader(HeaderName, Title, Label);
	Head.SetHeaderWidth(W);
	Head.SetPosition(X, Y);
	return Head;
}

// Changes the header's text once its clip exists. The clip drops a text sent before that, and the header's own copy of
// it then hides the miss ("undefined" shows in its place): a caller that runs every refresh sends it again on the next.
static function SetHeaderText(UIX2PanelHeader Head, string Title, string Label)
{
	if (Head.bIsInited)
	{
		Head.SetText(Title, Label);
	}
}

// A shaded band, the background of every other row of a list.
static function UIPanel ShadeRow(UIPanel Owner, name RowName, float X, float Y, float W, float H)
{
	local UIPanel Row;

	Row = Owner.Spawn(class'UIPanel', Owner);
	Row.bAnimateOnInit = false;
	Row.bIsNavigable = false;
	Row.InitPanel(RowName, class'UIUtilities_Controls'.const.MC_X2BackgroundShading);
	Row.SetPosition(X, Y);
	Row.SetSize(W, H);
	Row.SetAlpha(ROW_SHADE_ALPHA);
	return Row;
}

// The game's body font at Size, with no colour: the row that shows it colours it, and a focused row inverts it.
static function string Sized(string Text, int Size)
{
	return class'UIUtilities_Text'.static.AddFontInfo(Text, false, false,, Size);
}

// Flash HTML in the game's body font (the title font when bTitle) at Size, in the colour Hex ("FFFFFF"); Align is
// "", "CENTER" or "RIGHT".
static function string Styled(string Text, int Size, string Hex, optional bool bTitle, optional string Align)
{
	local string Html;

	Html = "<font color='#" $ Hex $ "'>" $ class'UIUtilities_Text'.static.AddFontInfo(Text, false, bTitle,, Size) $ "</font>";
	return Align == "" ? Html : "<p align='" $ Align $ "'>" $ Html $ "</p>";
}

// A section label of a dialog: caps in the header's cyan, in the title font ("HOST HAS, YOU LACK").
static function string SectionLabel(string Text)
{
	return Styled(Caps(Text), 18, LABEL_COLOUR, true);
}

// A mod name in red inside a line of body text. The red is outside the game's palette on purpose: the palette's only red
// is too dark to read on the panel.
static function string Warn(string Text)
{
	return "<font color='#" $ MOD_NAME_COLOUR $ "'>" $ class'CoopChat'.static.Escape(Text) $ "</font>";
}

// A list of Rows rows of the game's two-column row, at X, Y and W wide. Fill it with NewRow.
static function UIList NewList(UIPanel Owner, name ListName, float X, float Y, float W, int Rows)
{
	local UIList Rowlist;

	Rowlist = Owner.Spawn(class'UIList', Owner);
	Rowlist.bAnimateOnInit = false;
	Rowlist.bSelectFirstAvailable = false;
	Rowlist.ItemPadding = LIST_ROW_PAD;
	Rowlist.InitList(ListName, X, Y, W, Rows * LIST_ROW_H);
	return Rowlist;
}

// The next row of a list made by NewList, named RowName (the name the screenshot log gives it).
static function CoopListRow NewRow(UIList Rowlist, name RowName)
{
	local CoopListRow Item;

	Item = CoopListRow(Rowlist.CreateItem(class'CoopListRow'));
	Item.bAnimateOnInit = false;
	Item.InitListItem(RowName);
	return Item;
}
