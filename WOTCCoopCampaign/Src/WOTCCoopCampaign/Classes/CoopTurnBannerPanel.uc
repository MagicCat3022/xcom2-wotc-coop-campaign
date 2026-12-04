//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBannerPanel.uc
//  PURPOSE: The top-centre column of a mission, on CoopHUDScreen: the turn banner ("YOUR TURN" / "ANN'S TURN",
//           CoopTurnBanner) and under it what the player whose turn it is does (CoopPresence's line and feed,
//           SetLine), in a box sized to its text. The column starts below the base game's SQUAD
//           CONCEALED label (UITacticalHUD, UI y 125-153). CoopHUDScreen loads after the tactical screens, so the
//           column draws over the world's objective markers. Every turn box goes after a few seconds; the turn stays
//           on the game's second turn counter (CoopTurnCounter) while it lasts. Each box slides in and out
//           (CoopMotion), so each sits in an unanchored clip of this anchored holder. The panel also keeps the
//           presence side of the map: it sends this player's presence and reports the other player's abilities
//           (PresenceTick, ten times a second), and CoopHUDScreen draws the marker and the unit tag.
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
var string LineShown;
var string FeedShown;        // the feed line on screen now
var int FeedShownSlot;
var float FeedUntil;
var int PresenceTicks;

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
	ListenForAbilities();
	SetTimer(0.1f, true, nameof(PresenceTick));
	return self;
}

// Shows Text in the player's color for a few seconds.
simulated function ShowText(string Text, string HexColor)
{
	BannerText.SetHTMLText(BannerHtml(Text, HexColor));
	BannerShown = Text;
	class'CoopMotion'.static.SlideIn(Banner);
	ClearTimer(nameof(HideBanner));
	SetTimer(BANNER_SECONDS, false, nameof(HideBanner));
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

// The game's 'AbilityActivated' event on this map (the screen lives as long as the map), for CoopPresence's feed.
simulated function ListenForAbilities()
{
	local Object ThisObj;

	ThisObj = self;
	`XEVENTMGR.RegisterForEvent(ThisObj, 'AbilityActivated', OnAbilityActivated, ELD_OnStateSubmitted);
	`log("co-op HUD: listening for abilities to report",, 'CoopHUD');
}

function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name EventID, Object CallbackData)
{
	class'CoopPresence'.static.AbilityUsed(EventData, EventSource, GameState);
	return ELR_NoInterrupt;
}

// Ten times a second in a mission: send our presence (4 times a second) and draw the other player's.
simulated function PresenceTick()
{
	local int Slot;
	local string Line, HexColor;

	PresenceTicks++;
	if (PresenceTicks % 3 == 0)
	{
		class'CoopPresence'.static.Tick();
	}
	// the feed: abilities the other player's units used, each for a few seconds
	if (FeedUntil > 0 && (WorldInfo.RealTimeSeconds >= FeedUntil || FeedShownSlot == class'CoopPresence'.default.LeftSlot))
	{
		FeedUntil = 0;
		FeedShown = "";
	}
	if (FeedUntil == 0 && class'CoopPresence'.static.TakeFeed(FeedShown, FeedShownSlot))
	{
		FeedUntil = WorldInfo.RealTimeSeconds + 4.0;
		`log("feed shown:" @ FeedShown,, 'CoopHUD');
	}
	if (!class'CoopPresence'.static.Current(Slot))
	{
		HidePresence();
		return;
	}
	HexColor = class'CoopUnitFlag'.static.OwnerColor(Slot);
	Line = class'CoopPresence'.static.Line();
	SetLine(Line, FeedShown, HexColor);
	CoopHUDScreen(Screen).ShowMarkers(Slot, HexColor);
}

simulated function SetLine(string Line, string Feed, string HexColor)
{
	if ((Line $ Feed) == LineShown)
	{
		return;
	}
	LineShown = Line $ Feed;
	SetPresence(Line, Feed, HexColor);
	if (Line != "" || Feed != "")
	{
		`log("presence line:" @ Line $ (Feed != "" ? " / " $ Feed : ""),, 'CoopHUD');
	}
}

simulated function HidePresence()
{
	CoopHUDScreen(Screen).HideMarkers();
	SetLine("", FeedShown, "FFFFFF");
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
// (@waitbanner). While another player's turn lasts, its banner part stays, as it stays on the turn counter.
static function string Shown(Actor AnyActor)
{
	local CoopTurnBannerPanel Panel;

	foreach AnyActor.AllActors(class'CoopTurnBannerPanel', Panel)
	{
		return (Panel.BannerShown != "" ? Panel.BannerShown $ " (player " $ Panel.BannerSlot $ ")" : class'CoopTurnCounter'.static.OtherTurn())
			@ "|" @ Panel.PresenceShown;
	}
	return "";
}
