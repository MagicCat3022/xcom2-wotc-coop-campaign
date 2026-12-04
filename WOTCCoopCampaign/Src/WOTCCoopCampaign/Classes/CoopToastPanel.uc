//---------------------------------------------------------------------------------------
//  FILE:    CoopToastPanel.uc
//  PURPOSE: The toasts (every map), on CoopHUDScreen: a short banner when a player joins, leaves, reconnects or comes
//           back (CoopRoster.Toast). One toast at a time, each for TOAST_SECONDS; in a mission in one spot above the
//           turn banner, clear of the soldier the camera centres, the ability bar and the shot HUD. The toast slides
//           in and out (CoopMotion), so it sits in an unanchored clip of this anchored holder. On the Avenger every
//           toast is one of the game's notices instead, bottom left (PostNotice).
//---------------------------------------------------------------------------------------
class CoopToastPanel extends UIPanel;

const TOAST_W = 640;
const TOAST_W_LONG = 960;
const TOAST_LONG_CHARS = 48;   // a longer toast gets the wide box and a smaller font, to stay on one line
const TOAST_PANEL_GAP = 15;    // off a mission, between the toast's right end and the player list
const TOAST_Y = 190;           // off a mission
const TOAST_Y_MISSION = 108;   // in a mission: over the base game's SQUAD CONCEALED label (UI y 125-153), between its
                               // icon (to 110) and the turn banner (CoopTurnBannerPanel.BANNER_Y); the banner's column
                               // under it reaches the flag of the soldier the camera centres
const TOAST_SECONDS = 4.0;
const NOTICE_SECONDS = 10.0;  // a notice banner stays this long (UIEventNotices.NotifyBanner)
const NOTICE_TITLE_CHARS = 28; // the notice's bar holds about this many characters of its title; a longer line goes under it
const NOTICE_SUB_CHARS = 40;   // and about this many of the line under it

var UIPanel Clip;
var UIBGBox BG;
var UIText Text;
var string Now;                // the toast on screen
var float Until;
var int NewsSlot;              // the player whose news (CoopRoster.PlayerNews) the toast on screen is (-1: not news)
var bool bWaiting;             // a toast waits for the notices (PostNotice)

simulated function CoopToastPanel InitToast()
{
	InitPanel('CoopToastHolder');
	AnchorTopCenter();
	SetY(class'CoopSession'.static.InTactical() ? TOAST_Y_MISSION : TOAST_Y);
	Clip = Spawn(class'UIPanel', self).InitPanel('CoopToastPanel');
	BG = Spawn(class'UIBGBox', Clip);
	BG.InitBG('CoopToastBox', -TOAST_W / 2, 0, TOAST_W, 50, eUIState_Highlight);
	Text = Spawn(class'UIText', Clip);
	Text.InitText('CoopToastText', "");
	Text.SetPosition(-TOAST_W / 2, 9);
	Text.SetWidth(TOAST_W);
	Clip.Hide();
	return self;
}

// The toast's box on screen, "UI y TOP to BOTTOM, x LEFT to RIGHT of the centre", for the shots
// (CoopContentTests.LogDrawnControls).
simulated function string BoxText()
{
	local int Top;

	Top = int(Y + Clip.Y + BG.Y);
	return "UI y" @ Top @ "to" @ Top + int(BG.Height) $ ", x" @ int(BG.X) @ "to" @ int(BG.X + BG.Width)
		@ "of the centre";
}

// A toast's Flash HTML. A player's name in Line shows as written, its "<" and "&" too.
static function string ToastHtml(string Line, bool bLong)
{
	return "<p align='CENTER'><font size='" $ (bLong ? 20 : 24) $ "' color='#FFFFFF'><b>" $ class'CoopChat'.static.Escape(Line) $ "</b></font></p>";
}

// On the Avenger a toast is a notice of the game's own feed (UIEventNotices, bottom left), shown while the notices can
// show it (CoopAvengerFeed.NoticesReady). A toast waits while a room screen, the Armory or a dialog has the notices
// off; the log says so once.
simulated function PostNotice()
{
	local string Line, Title, Sub;
	local int Cut;

	if (Until > 0 && WorldInfo.RealTimeSeconds >= Until)
	{
		Until = 0;
	}
	if (class'CoopRoster'.default.Toasts.Length == 0)
	{
		bWaiting = false;
		return;
	}
	if (!class'CoopAvengerFeed'.static.NoticesReady())
	{
		if (!bWaiting)
		{
			bWaiting = true;
			`log("toast waits: the notices are not ready:" @ class'CoopRoster'.default.Toasts[0].Text @ "(" $ class'CoopAvengerFeed'.static.NoticesState() $ ")",, 'CoopHUD');
		}
		return;
	}
	bWaiting = false;
	Line = class'CoopRoster'.default.Toasts[0].Text;
	class'CoopRoster'.default.Toasts.Remove(0, 1);
	Title = Line;
	if (Len(Line) > NOTICE_TITLE_CHARS)
	{
		// the title ends at the last space within its width; the rest goes under it, cut with "..." when it is long
		Cut = NOTICE_TITLE_CHARS;
		while (Cut > 8 && Mid(Line, Cut, 1) != " ")
		{
			Cut--;
		}
		Title = Left(Line, Cut);
		Sub = Mid(Line, Cut + 1);
		if (Len(Sub) > NOTICE_SUB_CHARS)
		{
			Sub = Left(Sub, NOTICE_SUB_CHARS - 3) $ "...";
		}
	}
	class'CoopAvengerFeed'.static.LocalPres().NotifyBanner(Title, class'UIUtilities_Image'.const.EventQueue_Staff, Sub);
	Until = WorldInfo.RealTimeSeconds + NOTICE_SECONDS;
	Now = Line;
	`log("toast shown:" @ Line,, 'CoopHUD');
}

// One toast at a time, each for TOAST_SECONDS; it slides out, and the next one slides in at the next refresh. A player's
// news (CoopRoster.PlayerNews) replaces the toast on screen at once, and its text changes in place. Another player's news
// on screen keeps its time.
simulated function Refresh()
{
	local string Line;
	local bool bLong;
	local int W, BoxX;

	if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		PostNotice();
		return;
	}

	if (Until > 0 && WorldInfo.RealTimeSeconds < Until)
	{
		if (class'CoopRoster'.default.Toasts.Length == 0 || !class'CoopRoster'.default.Toasts[0].bNews
			|| (NewsSlot != -1 && NewsSlot != class'CoopRoster'.default.Toasts[0].Slot))
		{
			return;
		}
	}
	else if (Until > 0)
	{
		Until = 0;
		class'CoopMotion'.static.SlideOut(Clip);
		return;
	}
	if (class'CoopRoster'.default.Toasts.Length == 0)
	{
		return;
	}
	Line = class'CoopRoster'.default.Toasts[0].Text;
	NewsSlot = class'CoopRoster'.default.Toasts[0].bNews ? class'CoopRoster'.default.Toasts[0].Slot : -1;
	class'CoopRoster'.default.Toasts.Remove(0, 1);
	bLong = Len(Line) > TOAST_LONG_CHARS;
	W = bLong ? TOAST_W_LONG : TOAST_W;
	BoxX = -W / 2;
	if (!class'CoopSession'.static.InTactical())
	{
		// off a mission the player list hangs at the top right, level with the toast: the toast's right end stays left of it
		BoxX = Min(BoxX, class'UIMovie'.default.UI_RES_X / 2 - class'CoopPlayersPanel'.const.PANEL_W - class'CoopBatonPanel'.const.EdgeGap
			- TOAST_PANEL_GAP - W);
	}
	BG.SetSize(W, 50);
	BG.SetX(BoxX);
	Text.SetWidth(W);
	Text.SetPosition(BoxX, bLong ? 12 : 9);
	Text.SetHTMLText(ToastHtml(Line, bLong));
	class'CoopMotion'.static.SlideIn(Clip);
	Until = WorldInfo.RealTimeSeconds + TOAST_SECONDS;
	Now = Line;
	`log("toast shown:" @ Line,, 'CoopHUD');
}

// The toast on screen now ("" = none), for the test harness.
static function string ToastShown(Actor AnyActor)
{
	local CoopToastPanel Panel;

	foreach AnyActor.AllActors(class'CoopToastPanel', Panel)
	{
		if (Panel.Until > 0 && Panel.WorldInfo.RealTimeSeconds < Panel.Until)
		{
			return Panel.Now;
		}
	}
	return "";
}
