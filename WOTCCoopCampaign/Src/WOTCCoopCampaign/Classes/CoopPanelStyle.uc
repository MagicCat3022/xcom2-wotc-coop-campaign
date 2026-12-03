//---------------------------------------------------------------------------------------
//  FILE:    CoopPanelStyle.uc
//  PURPOSE: The look of the mod's dialogs (CoopHostScreen, CoopJoinScreen, CoopDebriefScreen, CoopLoadingScreen,
//           CoopModsScreen) in the game's own parts, as UIArmory_Implants and UIMPShell_CustomGameCreateMenu use them:
//           the framed panel (a UIBGBox of MC_X2Background, its LibID set before InitBG), the panel header
//           (UIX2PanelHeader, then SetHeaderWidth), shaded rows (MC_X2BackgroundShading) for the dialogs that list
//           rows, and the game's title and body fonts (UIUtilities_Text.AddFontInfo).
//---------------------------------------------------------------------------------------
class CoopPanelStyle extends Object;

const ROW_SHADE_ALPHA = 60;     // the shading's strength, 0 to 100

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

// Flash HTML in the game's body font (the title font when bTitle) at Size, in the colour Hex ("FFFFFF"); Align is
// "", "CENTER" or "RIGHT".
static function string Styled(string Text, int Size, string Hex, optional bool bTitle, optional string Align)
{
	local string Html;

	Html = "<font color='#" $ Hex $ "'>" $ class'UIUtilities_Text'.static.AddFontInfo(Text, false, bTitle,, Size) $ "</font>";
	return Align == "" ? Html : "<p align='" $ Align $ "'>" $ Html $ "</p>";
}

// A mod name in the warning colour inside a line of body text.
static function string Warn(string Text)
{
	return "<font color='#" $ class'UIUtilities_Colors'.const.BAD_HTML_COLOR $ "'>" $ class'CoopChat'.static.Escape(Text) $ "</font>";
}
