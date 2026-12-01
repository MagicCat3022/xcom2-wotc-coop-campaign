//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBannerPanel.uc
//  PURPOSE: The top-centre column of a mission, on CoopHUDScreen: the turn banner ("YOUR TURN" / "ANN'S TURN",
//           CoopTurnBanner) and under it what the player whose turn it is does (CoopPresence's line and feed,
//           CoopHUDScreen.SetLine), in a box sized to its text. The column starts below the base game's SQUAD
//           CONCEALED label (UITacticalHUD, UI y 125-153). CoopHUDScreen loads after the tactical screens, so the
//           column draws over the world's objective markers. "YOUR TURN" goes after a few seconds; another player's
//           turn stays up while that player plays (a two-PC test: the host's player missed a 3.5 s "PLAYER 2'S TURN"
//           and saw nothing telling them the guest was playing), until the next banner or an enemy turn. Each box
//           slides in and out (CoopMotion), so each sits in an unanchored clip of this anchored holder.
//---------------------------------------------------------------------------------------
class CoopTurnBannerPanel extends UIPanel;

const BANNER_Y = 160;
const BANNER_WIDTH = 460;
const BANNER_HEIGHT = 54;
const BANNER_SECONDS = 3.5;
const GAP = 6;
const LINE_HEIGHT = 36;
const FEED_HEIGHT = 60;
const LINE_CHAR_PX = 8;     // UI px per character of the presence line (font size 20, bold), rounded up
const FEED_CHAR_PX = 7;     // of the feed line (font size 17)
const TEXT_PAD = 32;

var UIPanel Banner, Presence;
var UIBGBox BannerBox, PresenceBox;
var UIText BannerText, PresenceText;
var string BannerShown, PresenceShown;
var int BannerSlot;          // the player whose turn the banner shows
var int PresenceHeight;

simulated function CoopTurnBannerPanel InitBanner()
{
	InitPanel('CoopTurnBanner');
	AnchorTopCenter();
	SetPosition(0, BANNER_Y);
	Banner = Spawn(class'UIPanel', self).InitPanel('CoopTurnBannerClip');
	Banner.SetPosition(-BANNER_WIDTH / 2, 0);
	BannerBox = Spawn(class'UIBGBox', Banner);
	BannerBox.InitBG('CoopTurnBannerBox', 0, 0, BANNER_WIDTH, BANNER_HEIGHT, eUIState_Normal);
	BannerText = Spawn(class'UIText', Banner);
	BannerText.InitText('CoopTurnBannerText');
	BannerText.SetPosition(0, 6);
	BannerText.SetWidth(BANNER_WIDTH);
	Banner.Hide();
	Presence = Spawn(class'UIPanel', self).InitPanel('CoopLineClip');
	Presence.SetY(BANNER_HEIGHT + GAP);
	PresenceBox = Spawn(class'UIBGBox', Presence);
	PresenceBox.InitBG('CoopLineBox', 0, 0, BANNER_WIDTH, LINE_HEIGHT, eUIState_Normal);
	PresenceText = Spawn(class'UIText', Presence);
	PresenceText.InitText('CoopLineText');
	PresenceText.SetY(6);
	Presence.Hide();
	class'CoopTurnBanner'.static.ShowPending(self);
	return self;
}

// Shows Text in the player's color, for a few seconds or (bStay) until hidden.
simulated function ShowText(string Text, string HexColor, bool bStay)
{
	BannerText.SetHTMLText(BannerHtml(Text, HexColor));
	BannerShown = Text;
	class'CoopMotion'.static.SlideIn(Banner);
	ClearTimer(nameof(HideBanner));
	if (!bStay)
	{
		SetTimer(BANNER_SECONDS, false, nameof(HideBanner));
	}
}

// The banner's Flash HTML. A player's name in Text shows as written, its "<" and "&" too.
static function string BannerHtml(string Text, string HexColor)
{
	return "<p align='CENTER'><font size='30' color='#" $ HexColor $ "'><b>" $ class'CoopChat'.static.Escape(Text) $ "</b></font></p>";
}

simulated function HideBanner()
{
	if (BannerShown != "")
	{
		`log("turn banner hidden",, 'CoopBanner');
	}
	BannerShown = "";
	class'CoopMotion'.static.SlideOut(Banner);
}

// The presence line under the banner, in the player's color, and the feed line under it; both "" hide the box.
simulated function SetPresence(string Line, string Feed, string HexColor)
{
	local string Html;
	local int BoxWidth;

	PresenceShown = Line $ ((Line != "" && Feed != "") ? " / " : "") $ Feed;
	if (PresenceShown == "")
	{
		class'CoopMotion'.static.SlideOut(Presence);
		return;
	}
	if (Line != "")
	{
		Html = "<font size='20' color='#" $ HexColor $ "'><b>" $ Line $ "</b></font>";
	}
	if (Feed != "")
	{
		Html $= (Line != "" ? "<br/>" : "") $ "<font size='17' color='#FDCE2B'>" $ Feed $ "</font>";
	}
	BoxWidth = Max(Len(Line) * LINE_CHAR_PX, Len(Feed) * FEED_CHAR_PX) + TEXT_PAD;
	PresenceHeight = (Line != "" && Feed != "") ? FEED_HEIGHT : LINE_HEIGHT;
	PresenceText.SetWidth(BoxWidth);
	PresenceText.SetHTMLText("<p align='CENTER'>" $ Html $ "</p>");
	PresenceBox.SetSize(BoxWidth, PresenceHeight);
	Presence.SetX(-BoxWidth / 2);
	class'CoopMotion'.static.SlideIn(Presence);
}

// The UI y under the column's boxes, where CoopWaitPanel goes in a mission.
simulated function int BottomY()
{
	if (PresenceShown != "")
	{
		return BANNER_Y + BANNER_HEIGHT + GAP + PresenceHeight + GAP;
	}
	return BANNER_Y + BANNER_HEIGHT + GAP;
}

// What the column shows now, "<banner> (player <slot>) | <presence line>" ("" for a hidden part), for the test harness
// (@waitbanner).
static function string Shown(Actor AnyActor)
{
	local CoopTurnBannerPanel Panel;

	foreach AnyActor.AllActors(class'CoopTurnBannerPanel', Panel)
	{
		return Panel.BannerShown $ (Panel.BannerShown != "" ? " (player " $ Panel.BannerSlot $ ")" : "") @ "|" @ Panel.PresenceShown;
	}
	return "";
}
