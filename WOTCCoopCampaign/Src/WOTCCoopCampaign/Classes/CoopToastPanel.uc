//---------------------------------------------------------------------------------------
//  FILE:    CoopToastPanel.uc
//  PURPOSE: The toasts (every map), on CoopHUDScreen: a short banner when a player joins, leaves, reconnects or comes
//           back (CoopRoster.Toast). On the Avenger and in a mission every toast is one of the game's notices (PostNotice):
//           bottom left on the Avenger, bottom right in a mission, in the stack of the other players' ability notices
//           (CoopPresence.MAX_NOTICES at a time, the rest waits). Elsewhere (the main menu) one toast shows at a time,
//           each for TOAST_SECONDS, in a box at the top that slides in and out (CoopMotion), so it sits in an unanchored
//           clip of this anchored holder.
//           A refusal that answers the player's own click ("Ann moves this soldier") shows at once (ShowNow): the
//           oldest notice goes early to make room for it, and it never waits behind the queue.
//---------------------------------------------------------------------------------------
class CoopToastPanel extends UIPanel;

const TOAST_W = 640;
const TOAST_W_LONG = 960;
const TOAST_LONG_CHARS = 48;   // a longer toast gets the wide box and a smaller font, to stay on one line
const TOAST_PANEL_GAP = 15;    // between the toast's right end and the player list
const TOAST_Y = 190;
const TOAST_SECONDS = 4.0;
const NOTICE_SECONDS = 10.0;  // a notice banner stays this long (UIEventNotices.NotifyBanner)

var UIPanel Clip;
var UIBGBox BG;
var UIText Text;
var string Now;                // the toast box on screen
var float Until;
var array<string> NoticeLines; // the toasts shown as notices that have not run out
var array<float> NoticeUntil;
var int NewsSlot;              // the player whose news (CoopRoster.PlayerNews) the toast on screen is (-1: not news)
var bool bWaiting;             // a toast waits for the notices (PostNotice)

simulated function CoopToastPanel InitToast()
{
	InitPanel('CoopToastHolder');
	AnchorTopCenter();
	SetY(TOAST_Y);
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

// On the Avenger and in a mission a toast is a notice of the game's own feed (UIEventNotices), shown while the notices
// can show it (NoticesReady). A toast waits while a room screen, the Armory or a dialog has the notices off, or the
// stack is full; the log says so once.
static function bool NoticesReady()
{
	return class'CoopSession'.static.InTactical() ? class'CoopPresence'.static.NoticesReady() : class'CoopAvengerFeed'.static.NoticesReady();
}

simulated function PostNotice()
{
	local string Line;
	local int i;

	for (i = NoticeLines.Length - 1; i >= 0; i--)
	{
		if (WorldInfo.RealTimeSeconds >= NoticeUntil[i])
		{
			NoticeLines.Remove(i, 1);
			NoticeUntil.Remove(i, 1);
		}
	}
	if (class'CoopRoster'.default.Toasts.Length == 0)
	{
		bWaiting = false;
		return;
	}
	if (!NoticesReady())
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
	class'CoopAvengerFeed'.static.PostLine(class'CoopAvengerFeed'.static.LocalPres(), Line);
	NoticeLines.AddItem(Line);
	NoticeUntil.AddItem(WorldInfo.RealTimeSeconds + NOTICE_SECONDS);
	`log("toast shown:" @ Line,, 'CoopHUD');
}

// A toast that answers what the player just did ("Ann moves this soldier": CoopSharedTurn and CoopTacticalController
// NotYourSoldier), shown now and not after the toasts that wait: when the game's notices show but have no room (two
// in a mission: CoopPresence.MAX_NOTICES), the oldest notice goes early (the game's own time-out removes it the same
// way, UIEventNotices' Active state) and this one takes its place. While the notices are off (a dialog, the loading
// overlay) or off the Avenger and missions, it waits at the front of the queue. A line on screen is not shown again;
// a line that waits moves to the front.
static function ShowNow(string Line)
{
	local CoopRoster.CoopToast Entry;
	local CoopToastPanel Panel, Each;
	local XComPresentationLayerBase Pres;
	local WorldInfo World;
	local bool bQueued;
	local int i;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (InStr(ToastShown(World), Line) != INDEX_NONE)
	{
		return;
	}
	i = class'CoopRoster'.default.Toasts.Find('Text', Line);
	bQueued = i != INDEX_NONE;
	if (bQueued)
	{
		class'CoopRoster'.default.Toasts.Remove(i, 1);
	}
	else
	{
		`log("toast:" @ Line,, 'CoopHUD');
	}
	foreach World.AllActors(class'CoopToastPanel', Each)
	{
		Panel = Each;
	}
	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Panel != none && (XComHeadquartersGame(World.Game) != none || class'CoopSession'.static.InTactical()))
	{
		while (!NoticesReady() && NoticesFull(Pres))
		{
			Panel.RetireOldest(Pres.m_kEventNotices);
		}
		if (NoticesReady())
		{
			class'CoopAvengerFeed'.static.PostLine(Pres, Line);
			Panel.NoticeLines.AddItem(Line);
			Panel.NoticeUntil.AddItem(World.RealTimeSeconds + NOTICE_SECONDS);
			`log("toast shown:" @ Line,, 'CoopHUD');
			return;
		}
	}
	Entry.Text = Line;
	Entry.Slot = -1;
	class'CoopRoster'.default.Toasts.InsertItem(0, Entry);
}

// The game's notices show and have one at least, so that only their room can keep a line from showing (the rest of
// NoticesReady holds).
static function bool NoticesFull(XComPresentationLayerBase Pres)
{
	return Pres != none && Pres.IsPresentationLayerReady() && Pres.m_kEventNotices != none && Pres.m_kEventNotices.bIsInited
		&& Pres.m_kEventNotices.IsInState('Active') && !class'CoopMissionLoading'.default.bActive
		&& Pres.m_kEventNotices.Notices.Length > 0;
}

// The oldest notice on screen goes now, as its time-out would remove it; a toast of ours among them leaves NoticeLines.
simulated function RetireOldest(UIEventNotices Notices)
{
	local string Title, Body;
	local int i;

	for (i = 0; i < NoticeLines.Length; i++)
	{
		class'CoopAvengerFeed'.static.SplitLine(NoticeLines[i], Title, Body);
		if (class'CoopChat'.static.Escape(Title) == Notices.Notices[0].DisplayString
			&& class'CoopChat'.static.Escape(Body) == Notices.Notices[0].Label)
		{
			NoticeLines.Remove(i, 1);
			NoticeUntil.Remove(i, 1);
			break;
		}
	}
	`log("notice retired early for a toast:" @ Notices.Notices[0].DisplayString @ "/" @ Notices.Notices[0].Label,, 'CoopHUD');
	if (Notices.Notices[0].ListItem != none)
	{
		Notices.Notices[0].ListItem.Remove();
	}
	Notices.Notices.Remove(0, 1);
	Notices.UpdateEventNotices();
}

// Off the Avenger and missions (PostNotice): one toast at a time, each for TOAST_SECONDS; it slides out, and the next one
// slides in at the next refresh. A player's news (CoopRoster.PlayerNews) replaces the toast on screen at once, and its
// text changes in place. Another player's news on screen keeps its time.
simulated function Refresh()
{
	local string Line;
	local bool bLong;
	local int W, BoxX;

	if (XComHeadquartersGame(WorldInfo.Game) != none || class'CoopSession'.static.InTactical())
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
	BoxX = Min(-W / 2, class'UIMovie'.default.UI_RES_X / 2 - class'CoopPlayersPanel'.const.PANEL_W - class'CoopBatonPanel'.const.EdgeGap
		- TOAST_PANEL_GAP - W);   // the player list hangs at the top right, level with the toast: the toast's right end stays left of it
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

// The toasts on screen now, joined with " | " ("" = none), for the test harness: the box's, and each notice that has not
// run out (two or more show at once).
static function string ToastShown(Actor AnyActor)
{
	local CoopToastPanel Panel;
	local string Out;
	local int i;

	foreach AnyActor.AllActors(class'CoopToastPanel', Panel)
	{
		if (Panel.Until > 0 && Panel.WorldInfo.RealTimeSeconds < Panel.Until)
		{
			Out = Panel.Now;
		}
		for (i = 0; i < Panel.NoticeLines.Length; i++)
		{
			if (Panel.WorldInfo.RealTimeSeconds < Panel.NoticeUntil[i])
			{
				Out $= (Out != "" ? " | " : "") $ Panel.NoticeLines[i];
			}
		}
	}
	return Out;
}
