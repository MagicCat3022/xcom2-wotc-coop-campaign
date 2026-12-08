//---------------------------------------------------------------------------------------
//  FILE:    CoopChat.uc
//  PURPOSE: Text chat between players: "CoopChat"(slot, text). The game's multiplayer chat window shows it, on the
//           Avenger and in a mission, for 2-4 players: each line reads "<name>: text" in the player's colour, the
//           name being the co-op roster's, and is in the log; a line from another player plays the game's small-menu
//           sound. With 3-4 players the host forwards a guest's line to the other guests.
//           One window per machine (two would crash the screen: each adds a raw input handler, and removing one that
//           is not the last added is a red screen). GetWindow finds the window that exists, and spawns a
//           CoopChatWindow only where there is none and the UI is ready (a screen loaded earlier never shows). A guest
//           in a mission has the game's own window: it keeps it and takes its Enter and Escape keys (TakeKeys,
//           CoopChatKeys), so its line goes out under the co-op name.
//           A window takes text and keys once its Flash clip has loaded (bIsInited); before that the game's own calls
//           are dropped. Lines and an open request that come earlier wait here (Waiting, bOpenWhenReady), and Flush
//           hands them to the window when it has loaded (CoopChatWindow.OnInit; Warm for the game's window).
//           Opened by the key H (XComInput.ini) in a mission, which runs the console command CoopChat
//           (CoopTacticalController), and on the Avenger by the same key through the HQ input class: both call KeyOpen
//           or Open. Also from the Control box's Chat button (CoopBatonPanel) and the follow bar's (CoopFollowBar).
//           Open opens the window's input row: the player types, Enter sends, Escape closes.
//           The window shows over the Avenger's rooms, the Geoscape and a mission's HUD only. Over every other screen
//           (Armory, Squad Select, a menu, a dialog) it hides (Refresh, from UIScreenListener_CoopChat's timer and events;
//           bHidden), with its row closed first, and a line that arrives meanwhile also shows as a notice of the game's own
//           (QueueNotice, PostNotices: bottom left on the Avenger, bottom right in a mission, at most two there).
//           A framed see-through panel (CoopChatBacking, placed by SyncBacking) sits behind the lines and the row, as big
//           as they are. With the row open it also draws the input field's frame and a muted prompt, and the window's
//           own background is hidden and its text field and toggle icons are moved into the panel (StyleClip); the
//           field takes the focus, so its caret blinks (FocusField).
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopChat extends Object config(CoopCampaign);

const MAX_CHARS = 120;

const MAX_WAITING = 30;

var config bool bInited;                // config only so the default may be written
var config array<string> Waiting;       // Flash HTML lines for a window that has not loaded yet
var config bool bOpenWhenReady;         // an open request that came before the window had loaded

// The backing, in UI units (the 1920x1080 stage, which the window's clip uses too): the lowest line ends above the
// input row. The clip's own field (tfInput) is 24 high at y 496 and its two toggle icons 20 high; StyleClip moves the
// icons and narrows the field to fit the panel.
const LINES_BOTTOM = 494;
const LINE_H = 20;          // one line of the window's text (measured on the clip: its lines are 20 apart)
const ICON_BAND = 28;       // the toggle icons' row above the lines, with the row open
const ICON_TOP = 6;         // an icon starts this far under the panel's top
const FIELD_TOP = 492;      // the input field's frame; the window's text field sits inside it
const FIELD_H = 32;
const FIELD_X = 8;          // the frame's distance from the panel's sides
const FIELD_INSET = 30;     // the window's text field is this much narrower than the panel
const BACK_PAD = 8;
const OPEN_W = 420;         // the panel with the row open (wider when a line is)
const MAX_W = 520;          // the panel with a line that wraps
const MIN_W = 86;           // the panel with the shortest line
const TEXT_X = 15;          // the lines start here
const CHAR_W = 7;           // an average character
const ROW_CHARS = 70;       // a line wraps after this many characters
const MAX_ROWS = 10;
const LINE_SECONDS = 8;     // the window's lines are bright for 5 s, fade, and are gone 8 s after they came: the backing stays as long as they show
const INPUT_COLOUR = 12189695;  // 0xB9FFFF, the colour of the game's own chat line
const FOCUS_TRIES = 2;      // focus calls after an open: the clip's own opening may take the focus again

const NOTICES_AVENGER = 3;  // notices on screen at once, as CoopAvengerFeed: each is 88 UI units high and stays 10 s
const NOTICES_MISSION = 2;  // in a mission they stack up from the bottom right: two keep them off the map's middle
const NOTICES_MENU = 1;     // over a game screen that owns the bottom left (the Armory, Squad Select): a second banner would
                            // cover its frame, so it waits until the first is gone
const MAX_NOTICE_WAITING = 6;
const NOTICE_CHARS = 30;    // a notice's text is cut after this many characters: the banner's fill is about as wide

// A hidden chat line as the game's banner shows it: the sender as the title, the text under it.
struct NoticeLine
{
	var string Title;
	var string Text;
};

// A line the window shows: when it came and how many rows and characters it takes, for the backing's size.
struct ShownLine
{
	var string Html;
	var float At;
	var int Rows;
	var int Chars;
};

var config array<ShownLine> LineLog;
var config bool bHidden;                // a game screen owns the window's area: the window and its backing are hidden
var config bool bWeHid;                 // the window was hidden by Refresh, so Refresh shows it again
var config array<NoticeLine> NoticeWaiting;  // lines that arrived while hidden, for the game's notices
var config int FocusTries;              // focus calls left for the row that opened
var config bool bOpenDropped;           // Open ran while a game screen hid the window: the harness's @chatsend opens the row once it shows

static function Init()
{
	local CoopChat Chat;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Chat = new class'CoopChat';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Chat.OnRemoteCommand);
}

// A machine with no window needs one once the UI is ready for screens; with one, it does not (a second window
// crashes the screen).
static function bool NeedsWindow(int Existing, bool bUiReady)
{
	return Existing <= 0 && bUiReady;
}

// The row takes keys and text only when the window's Flash clip has loaded and the row is open: the game's OpenChat
// sets m_bIsActive even when the clip is not there to show it.
static function bool RowOpen(bool bLoaded, bool bActive)
{
	return bLoaded && bActive;
}

// Whether a line is this machine's own, which the host forwarded back to it.
static function bool IsOwnLine(int Slot, int LocalSlot)
{
	return Slot == LocalSlot;
}

// The lines waiting for a window: the newest MAX_WAITING.
static function array<string> Queued(array<string> Lines, string Html)
{
	Lines.AddItem(Html);
	while (Lines.Length > MAX_WAITING)
	{
		Lines.Remove(0, 1);
	}
	return Lines;
}

// The window the game built is not ours: its keys send the Steam name until TakeKeys.
static function bool NeedsKeys(bool bIsCoopWindow)
{
	return !bIsCoopWindow;
}

// Whether the host forwards a line it received to the other guests: a host with more than one guest connected.
static function bool RelayWanted(bool bGuest, int Connected)
{
	return !bGuest && Connected > 1;
}

// The chat window of this machine, of any class: the game's own or ours; none while there is none.
static function UIMultiplayerChatManager Find()
{
	local UIMultiplayerChatManager Chat;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIMultiplayerChatManager', Chat)
	{
		if (Chat.Movie != none && !Chat.bIsRemoved)
		{
			return Chat;
		}
	}
	return none;
}

// The window to use: the one that exists, else a new CoopChatWindow in the modal movie, which is not on the screen
// stack (a pushed screen takes the HUD's focus). None while there is none and the UI is not ready for a screen (a
// guest's mission builds the game's window before that: the caller asks again). The window may not have loaded yet
// (bIsInited).
static function UIMultiplayerChatManager GetWindow()
{
	local UIMultiplayerChatManager Chat;
	local XComPresentationLayerBase Pres;

	Chat = Find();
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || !NeedsWindow(Chat != none ? 1 : 0, Pres.IsPresentationLayerReady()) || Pres.GetModalMovie() == none)
	{
		return Chat;
	}
	Chat = Pres.Spawn(class'CoopChatWindow', Pres);
	Chat.InitScreen(XComPlayerController(Pres.Owner), Pres.GetModalMovie());
	Pres.GetModalMovie().LoadScreen(Chat);
	`log("chat window created in the modal movie",, 'CoopChat');
	return Chat;
}

// Gets the window ready before anyone clicks Chat, so the first click opens the row at once: a guest's window, which
// the game built before the HUD, gets the co-op keys (so the game's J key sends under the co-op name too), and a machine
// with no window gets a new one. False until a window has loaded; the caller asks again.
static function bool Warm()
{
	local UIMultiplayerChatManager Chat;

	Chat = GetWindow();
	if (Chat == none || !Chat.bIsInited)
	{
		return false;
	}
	if (NeedsKeys(CoopChatWindow(Chat) != none))
	{
		TakeKeys(Chat);
	}
	Flush(Chat);
	return true;
}

// The lines and the open request that waited for a window that has now loaded.
static function Flush(UIMultiplayerChatManager Chat)
{
	local array<string> Lines;
	local string Line;

	Lines = default.Waiting;
	default.Waiting.Length = 0;
	foreach Lines(Line)
	{
		Append(Chat, Line);
	}
	if (default.bOpenWhenReady)
	{
		default.bOpenWhenReady = false;
		Open();
	}
}

// The window's Enter and Escape keys are the raw input's handler. A text input dialog (UIInputDialogue) sets that
// handler itself and leaves it set, so each open sets it again. A window of ours has its own handler, which sends
// through OnAccept; the game's window gets CoopChatKeys.
static function TakeKeys(UIMultiplayerChatManager Chat)
{
	local XComInputBase Input;
	local CoopChatKeys Keys;

	if (Chat.PC == none)
	{
		return;
	}
	Input = XComInputBase(Chat.PC.PlayerInput);
	if (Input == none)
	{
		return;
	}
	if (NeedsKeys(CoopChatWindow(Chat) != none))
	{
		Keys = new class'CoopChatKeys';
		Keys.Chat = Chat;
		Input.RawInputListener = Keys.OnRawKey;
	}
	else
	{
		Input.RawInputListener = Chat.RawInputHandler;
	}
}

// The window's input row opens: the player types and presses Enter. Opens at once; while there is no window or it has
// not loaded, the request waits for it (Flush). Over a screen that hides the window (Refresh) it does nothing.
static function Open()
{
	local UIMultiplayerChatManager Chat;

	if (default.bHidden)
	{
		default.bOpenDropped = true;
		`log("chat input not opened: a game screen owns the window's area",, 'CoopChat');
		return;
	}
	Chat = GetWindow();
	if (Chat == none || !Chat.bIsInited)
	{
		default.bOpenWhenReady = true;
		`log("chat input requested: the window has not loaded",, 'CoopChat');
		return;
	}
	TakeKeys(Chat);
	if (!Chat.m_bIsActive)
	{
		Chat.OpenChat();
		default.FocusTries = FOCUS_TRIES;
		`log("chat input opened",, 'CoopChat');
	}
	SyncBacking();
}

// The key H on the Avenger (CoopHeadquartersInput, on release): opens the row. True when the key was taken; false in a
// session with no co-op, while the player types (the key is a letter then) and while a game screen hides the window,
// so the key goes on to the screen.
static function bool KeyOpen()
{
	if (!class'CoopRole'.static.CoopActive() || default.bHidden || IsTyping())
	{
		return false;
	}
	Open();
	return true;
}

// The window's row is open: the player is typing a line.
static function bool IsOpen(UIMultiplayerChatManager Chat)
{
	return Chat != none && RowOpen(Chat.bIsInited, Chat.m_bIsActive);
}

static function bool IsTyping()
{
	return IsOpen(Find());
}

// Enter in the window's row: the typed line goes out as the co-op chat's, and the row closes.
static function Submit(UIMultiplayerChatManager Chat, string Text)
{
	Chat.CloseChat();
	Say(Text);
	SyncBacking();
}

// A session ended (the guest stopped, the host closed its server, the main menu opened): lines and an open request
// that waited for a window belong to it and are dropped, so the next session's window neither shows them nor opens its
// row by itself.
static function Reset()
{
	default.Waiting.Length = 0;
	default.bOpenWhenReady = false;
	default.bOpenDropped = false;
	default.LineLog.Length = 0;
	default.NoticeWaiting.Length = 0;
	default.FocusTries = 0;
	default.bHidden = false;
	default.bWeHid = false;
}

// The stack's screens from the top down, in the order they decide: the window shows when the first screen that is
// not an overlay is one of the four that leave its area free.
static function bool ShowsOver(array<class<UIScreen> > Stack)
{
	local class<UIScreen> Screen;

	foreach Stack(Screen)
	{
		if (ClassIsChildOf(Screen, class'UIAvengerHUD') || ClassIsChildOf(Screen, class'UIFacilityGrid')
			|| ClassIsChildOf(Screen, class'UIStrategyMap') || ClassIsChildOf(Screen, class'UITacticalHUD'))
		{
			return true;
		}
		if (!IsOverlay(Screen))
		{
			return false;
		}
	}
	return false;
}

// A screen on the stack that covers no part of the view: the debug red screens, the mouse guard, the notices, the
// mission's own HUD layers and the game's chat window itself.
static function bool IsOverlay(class<UIScreen> Screen)
{
	return ClassIsChildOf(Screen, class'UIRedScreen') || ClassIsChildOf(Screen, class'UIMouseGuard')
		|| ClassIsChildOf(Screen, class'UIEventNotices') || ClassIsChildOf(Screen, class'UITurnOverlay')
		|| ClassIsChildOf(Screen, class'UISpecialMissionHUD') || ClassIsChildOf(Screen, class'UIUnitFlagManager')
		|| ClassIsChildOf(Screen, class'UIEnemyArrowContainer') || ClassIsChildOf(Screen, class'UIChallengeModeHUD')
		|| ClassIsChildOf(Screen, class'UIMultiplayerChatManager');
}

// Refresh: reads the screen stack and hides or shows the window and its backing when the answer changed. Removing is a
// screen that is going and still on the stack. Nothing changes while the stack is empty (a map is loading).
static function Refresh(optional UIScreen Removing)
{
	local XComPresentationLayerBase Pres;
	local array<class<UIScreen> > Classes;
	local UIMultiplayerChatManager Chat;
	local string Over;
	local bool bHide;
	local int i;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres == none || Pres.ScreenStack == none)
	{
		return;
	}
	for (i = 0; i < Pres.ScreenStack.Screens.Length; i++)
	{
		if (Pres.ScreenStack.Screens[i] != none && Pres.ScreenStack.Screens[i] != Removing)
		{
			Classes.AddItem(Pres.ScreenStack.Screens[i].Class);
			Over @= Pres.ScreenStack.Screens[i].Class.Name;
		}
	}
	if (Classes.Length == 0)
	{
		return;
	}
	bHide = !ShowsOver(Classes);
	if (bHide != default.bHidden)
	{
		default.bHidden = bHide;
		Chat = Find();
		if (bHide && IsOpen(Chat))
		{
			Chat.CloseChat();   // before the window hides: the row's keys go back to the screen under it
		}
		`log("chat window" @ (bHide ? "hidden" : "shown again") @ "with the stack" @ Over,, 'CoopChat');
		ShowWindow(Find());
		SyncBacking();   // the backing goes with the window at once, whatever the HUD's timer does
		return;
	}
	ShowWindow(Find());
}

// The window hides or shows as bHidden says. Only a window this code hid is shown again: the window's own mute toggle
// hides it too, and stays.
static function ShowWindow(UIMultiplayerChatManager Chat)
{
	if (Chat == none || !Chat.bIsInited)
	{
		return;
	}
	if (default.bHidden)
	{
		if (Chat.bIsVisible)
		{
			Chat.Hide();
			default.bWeHid = true;
		}
	}
	else if (default.bWeHid)
	{
		default.bWeHid = false;
		if (!Chat.m_bMuteChat)
		{
			Chat.Show();
		}
	}
}

// The lines that show at Now: their rows and the longest one's characters. The window shows its whole history while
// its newest line is younger than LINE_SECONDS (a new line brings the older ones back, measured in the lab), so the
// lines count together or not at all.
static function int LiveRows(array<ShownLine> Lines, float Now, out int Chars)
{
	local ShownLine Line;
	local float Newest;
	local int Rows;

	Chars = 0;
	foreach Lines(Line)
	{
		if (Line.At <= Now)
		{
			Newest = FMax(Newest, Line.At);
		}
	}
	if (Newest <= 0 || Now - Newest >= LINE_SECONDS)
	{
		return 0;
	}
	foreach Lines(Line)
	{
		if (Line.At <= Now)
		{
			Rows += Line.Rows;
			Chars = Max(Chars, Line.Chars);
		}
	}
	return Rows;
}

// The backing's rectangle: as tall as the lines (Rows) and, with the row open, from the toggle icons' row over them to
// under the input field's frame; as wide as the longest line, and at least OPEN_W with the row open. False when there
// is nothing to back.
static function bool BackingRect(int Rows, int Chars, bool bRowOpen, out int X, out int Y, out int W, out int H)
{
	local int Top, Bottom;

	if (Rows <= 0 && !bRowOpen)
	{
		return false;
	}
	Top = LINES_BOTTOM - Min(Rows, MAX_ROWS) * LINE_H - BACK_PAD;
	Bottom = LINES_BOTTOM + BACK_PAD;
	W = Clamp(Min(Chars, ROW_CHARS) * CHAR_W + 2 * TEXT_X, MIN_W, MAX_W);
	if (bRowOpen)
	{
		Top -= ICON_BAND;
		Bottom = FIELD_TOP + FIELD_H + BACK_PAD;
		W = Max(W, OPEN_W);
	}
	X = 0;
	Y = Top;
	H = Bottom - Top;
	return true;
}

// A line's rows: it wraps after ROW_CHARS characters.
static function int RowsOf(int Chars)
{
	return Max(1, (Chars + ROW_CHARS - 1) / ROW_CHARS);
}

// The characters of a line's Flash HTML that show: the text, without the font tag around it ("<font color='#RRGGBB'>"
// is 22 characters, "</font>" 7).
static function int CharsOf(string Html)
{
	return Max(1, Len(Html) - 29);
}

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

// A line went into the window: the backing counts it, and the lines before it, for LINE_SECONDS.
static function Remember(string Html)
{
	local ShownLine Line;

	Line.Html = Html;
	Line.At = Now();
	Line.Chars = CharsOf(Html);
	Line.Rows = RowsOf(Line.Chars);
	default.LineLog.AddItem(Line);
	while (default.LineLog.Length > MAX_WAITING)
	{
		default.LineLog.Remove(0, 1);
	}
}

// The lines that still show, and the rectangle their text takes; false when none shows (the harness's box log).
static function bool TextRect(out int X, out int Y, out int W, out int H, out string Html)
{
	local ShownLine Line;
	local int Rows, Chars;

	Rows = LiveRows(default.LineLog, Now(), Chars);
	if (Rows <= 0 || default.bHidden)
	{
		return false;
	}
	foreach default.LineLog(Line)
	{
		Html $= (Html == "" ? "" : "<br>") $ Line.Html;
	}
	H = Min(Rows, MAX_ROWS) * LINE_H;
	X = TEXT_X;
	Y = LINES_BOTTOM - H;
	W = Clamp(Min(Chars, ROW_CHARS) * CHAR_W, 8 * CHAR_W, MAX_W - 2 * TEXT_X);
	return true;
}

static function CoopChatBacking FindBacking()
{
	local CoopChatBacking Backing;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopChatBacking', Backing)
	{
		if (!Backing.bIsRemoved)
		{
			return Backing;
		}
	}
	return none;
}

// Shows, sizes or hides the backing as the window's lines and row ask (BackingRect). The backing is loaded into the 2D
// movie the first time it is wanted: the window is in the modal movie, which draws above it. (A screen loaded into the
// window's own movie after the window draws over it, and the window's clip has no call to move itself up.) With the
// row open the window's clip is fitted to the panel (StyleClip).
static function SyncBacking()
{
	local UIMultiplayerChatManager Chat;
	local CoopChatBacking Backing;
	local XComPresentationLayerBase Pres;
	local int Rows, Chars, X, Y, W, H;
	local bool bShow, bRow;

	Chat = Find();
	if (Chat == none || !Chat.bIsInited)
	{
		return;
	}
	bRow = IsOpen(Chat);
	Rows = LiveRows(default.LineLog, Now(), Chars);
	bShow = !default.bHidden && BackingRect(Rows, Chars, bRow, X, Y, W, H);
	Backing = FindBacking();
	if (Backing == none)
	{
		Pres = class'CoopAvengerFeed'.static.LocalPres();
		if (!bShow || Pres == none || !Pres.IsPresentationLayerReady() || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited)
		{
			return;
		}
		Backing = Pres.Spawn(class'CoopChatBacking', Pres);
		Backing.InitScreen(XComPlayerController(Pres.Owner), Pres.Get2DMovie());
		Pres.Get2DMovie().LoadScreen(Backing);
		`log("chat backing created in the 2D movie",, 'CoopChat');
	}
	bRow = bRow && bShow;
	Backing.Place(bShow, X, Y, W, H, bRow, bRow && Len(Chat.AS_GetInputText()) > 0);
	if (bRow)
	{
		StyleClip(Chat, Y, W);
	}
}

// The open row's Flash clip fitted to the panel: its own background hidden (the panel is the one look), the text field
// as wide as the panel's field frame with the game's chat colour, the toggle icons at the panel's top. The clip shows
// its background again by itself at the next open, so this runs on every sync while the row is open. The first
// FOCUS_TRIES syncs after an open also give the text field the focus.
static function StyleClip(UIMultiplayerChatManager Chat, int Top, int W)
{
	local string Path;

	Path = string(Chat.MCPath);
	Chat.Movie.SetVariableBool(Path $ ".bg._visible", false);
	Chat.Movie.SetVariableNumber(Path $ ".tfInput._width", W - FIELD_INSET);
	Chat.Movie.SetVariableNumber(Path $ ".tfInput.textColor", INPUT_COLOUR);
	Chat.Movie.SetVariableNumber(Path $ ".toggleLines._y", Top + ICON_TOP);
	Chat.Movie.SetVariableNumber(Path $ ".toggleSound._y", Top + ICON_TOP);
	if (default.FocusTries > 0)
	{
		default.FocusTries--;
		FocusField(Chat, Path $ ".tfInput");
	}
}

// Gives the window's text field the focus (Flash's Selection.setFocus), so its caret shows and typed characters go to
// it; logs the path Selection.getFocus reports after.
static function FocusField(UIMultiplayerChatManager Chat, string Field)
{
	local array<ASValue> Args;
	local ASValue Arg, Got, Caret;

	Arg.Type = AS_String;
	Arg.s = Field;
	Args.AddItem(Arg);
	Chat.Movie.Invoke("Selection.setFocus", Args);
	Args.Length = 0;
	Got = Chat.Movie.Invoke("Selection.getFocus", Args);
	Args.Length = 0;
	Caret = Chat.Movie.Invoke("Selection.getCaretIndex", Args);
	`log("chat input focus now:" @ (Got.Type == AS_String ? Got.s : "(none)") @ "caret=" $ (Caret.Type == AS_Number ? string(int(Caret.n)) : "(none)"),, 'CoopChat');
}

// UIScreenListener_CoopChat's timer: the window follows the stack, old lines drop out, the backing follows the lines and
// the notices of hidden lines go out.
static function Tick()
{
	Refresh();
	PostNotices();
	SyncBacking();
}

// A line from another player arrived while the window is hidden: it waits for the game's notices.
static function QueueNotice(int Slot, string Text)
{
	local NoticeLine Notice;

	Notice.Title = Escape(class'CoopRoster'.static.DisplayName(Slot));
	Notice.Text = Escape(CutText(Text, NOTICE_CHARS));
	default.NoticeWaiting.AddItem(Notice);
	while (default.NoticeWaiting.Length > MAX_NOTICE_WAITING)
	{
		default.NoticeWaiting.Remove(0, 1);
	}
}

// Text cut to about Max characters with "..." after it, when it is longer: at the last space before the limit (not inside
// a word, unless the word is longer than half the limit), without the comma or dash it ends on. The banner's fill is as wide
// as about 30 characters, and the chat log keeps the whole line.
static function string CutText(string Text, int Max)
{
	local int Cut;
	local string Head;

	if (Len(Text) <= Max)
	{
		return Text;
	}
	Cut = Max;
	while (Cut > Max / 2 && Mid(Text, Cut, 1) != " ")
	{
		Cut--;
	}
	if (Mid(Text, Cut, 1) != " ")
	{
		Cut = Max;
	}
	Head = Left(Text, Cut);
	while (Len(Head) > 1 && InStr(",;:- ", Right(Head, 1)) != INDEX_NONE)
	{
		Head = Left(Head, Len(Head) - 1);
	}
	return Head $ "...";
}

// Whether the game's notices have room for one more: three on the Avenger, two in a mission, one over a game screen that
// owns the Avenger's bottom left (bMenu: chat is hidden for it).
static function bool NoticeRoom(int Showing, bool bMission, optional bool bMenu = false)
{
	if (bMenu && !bMission)
	{
		return Showing < NOTICES_MENU;
	}
	return Showing < (bMission ? NOTICES_MISSION : NOTICES_AVENGER);
}

// The waiting lines go to the game's own notices, oldest first, while there is room. The notices are switched off over
// the rooms' screens (UIFacilityGrid, UIStrategyMap deactivate them: a banner then never times out), so they are
// switched on first: the lines wait here for hidden chat only. A notice that was on screen when they were switched off
// is hidden and frozen there (UIEventNotices times out only while Active): it would keep the one place over a game
// screen (the Armory) for as long as that screen is up, so it goes first.
static function PostNotices()
{
	local XComPresentationLayerBase Pres;
	local bool bMission;
	local NoticeLine Line;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	bMission = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()) != none;
	if (default.NoticeWaiting.Length > 0 && Pres != none && Pres.IsPresentationLayerReady() && Pres.m_kEventNotices != none
		&& Pres.m_kEventNotices.bIsInited && !class'CoopMissionLoading'.default.bActive && !Pres.m_kEventNotices.IsInState('Active'))
	{
		RetireFrozen(Pres.m_kEventNotices);
	}
	while (default.NoticeWaiting.Length > 0 && Pres != none && Pres.IsPresentationLayerReady() && Pres.m_kEventNotices != none
		&& Pres.m_kEventNotices.bIsInited && !class'CoopMissionLoading'.default.bActive
		&& NoticeRoom(Pres.m_kEventNotices.Notices.Length, bMission, default.bHidden))
	{
		Line = default.NoticeWaiting[0];
		default.NoticeWaiting.Remove(0, 1);
		if (!Pres.m_kEventNotices.IsInState('Active'))
		{
			Pres.m_kEventNotices.Activate();
		}
		Pres.NotifyBanner(Line.Title,, Line.Text);
		`log("chat notice shown:" @ Line.Title $ ":" @ Line.Text,, 'CoopChat');
	}
}

// The switched-off notices' frozen banners go, as their time-out would remove them (CoopToastPanel.RetireOldest)
static function RetireFrozen(UIEventNotices Notices)
{
	local CoopToastPanel Panel;

	foreach Notices.AllActors(class'CoopToastPanel', Panel)
	{
		break;
	}
	while (Panel != none && Notices.Notices.Length > 0)
	{
		Panel.RetireOldest(Notices, "frozen while the notices were off, for a chat line");
	}
}

// Test harness (@chatsend): the text goes into the open row's field and Enter reaches the input's raw handler as
// the engine sends it, so the window's own handler (or CoopChatKeys on the game's window) sends the line. The
// field's path in the Flash clip is not in the SDK: the first path that reads back is used and logged. False while no
// row is open. A key that came while a screen hid the window opened nothing (Open); the step waits for the screen to
// go and opens the row then, as the key pressed again would.
static function bool HarnessSend(string Text)
{
	local UIMultiplayerChatManager Chat;
	local string Typed, Field;

	Chat = Find();
	if (!IsOpen(Chat))
	{
		HarnessOpenDropped();
		return false;
	}
	Field = "tfInput.text";
	Chat.Movie.SetVariableString(Chat.MCPath $ "." $ Field, Text);
	Typed = Chat.AS_GetInputText();
	if (Typed == "")
	{
		Field = "tfInput.textField.text";
		Chat.Movie.SetVariableString(Chat.MCPath $ "." $ Field, Text);
		Typed = Chat.AS_GetInputText();
	}
	`log("chatsend field=" $ (Typed == "" ? "(none read back)" : Field) @ "typed=" $ Typed @ RawKey(Chat, 'Enter')
		@ "open=" $ class'CoopHarness'.static.BoolStr(Chat.m_bIsActive),, 'CoopChat');
	return true;
}

// Test harness: the row's open request was dropped over a screen that hid the window (Open) and the window shows
// again: open the row, once, and say so.
static function HarnessOpenDropped()
{
	if (default.bOpenDropped && !default.bHidden)
	{
		default.bOpenDropped = false;
		`log("chat harness: the screen that hid the window is gone; opening the input the key asked for",, 'CoopChat');
		Open();
	}
}

// Test harness (@chattype): the text goes into the open row's field and stays there, unsent, as typed characters would
// (the prompt goes with the next backing sync). False while no row is open. Waits for the window as @chatsend does.
static function bool HarnessType(string Text)
{
	local UIMultiplayerChatManager Chat;

	Chat = Find();
	if (!IsOpen(Chat))
	{
		HarnessOpenDropped();
		return false;
	}
	Chat.Movie.SetVariableString(Chat.MCPath $ ".tfInput.text", Text);
	`log("chattype typed=" $ Chat.AS_GetInputText(),, 'CoopChat');
	SyncBacking();
	return true;
}

// Test harness (@chatclose): Escape reaches the raw handler as the engine sends it. False while no row is open.
static function bool HarnessClose()
{
	local UIMultiplayerChatManager Chat;

	Chat = Find();
	if (!IsOpen(Chat))
	{
		return false;
	}
	`log("chatclose" @ RawKey(Chat, 'Escape') @ "open=" $ class'CoopHarness'.static.BoolStr(Chat.m_bIsActive),, 'CoopChat');
	return true;
}

// A key press and its release sent to the input's raw handler, as the engine sends them (ActionMask 1 and 32): what
// each returned (true: the handler took the key).
static function string RawKey(UIMultiplayerChatManager Chat, Name Key)
{
	local XComInputBase Input;
	local bool bPress, bRelease;

	Input = XComInputBase(Chat.PC.PlayerInput);
	bPress = Input.RawInputListener(Key, class'UIUtilities_Input'.const.FXS_ACTION_PRESS, false, false, false);
	bRelease = Input.RawInputListener(Key, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE, false, false, false);
	return "press=" $ class'CoopHarness'.static.BoolStr(bPress) @ "release=" $ class'CoopHarness'.static.BoolStr(bRelease);
}

static function Say(string Text)
{
	Text = Left(Text, MAX_CHARS);
	if (Text == "")
	{
		return;
	}
	Init();
	Send(class'CoopRole'.static.LocalSlot(), Text);
	Show(class'CoopRole'.static.LocalSlot(), Text);
}

static function Send(int Slot, string Text)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopChat", Params);
}

static function Show(int Slot, string Text)
{
	local UIMultiplayerChatManager Chat;
	local string Line;

	Line = class'CoopRoster'.static.SlotLabel(Slot) $ ":" @ Text;
	`log("chat" @ Line,, 'CoopChat');
	if (default.bHidden && !IsOwnLine(Slot, class'CoopRole'.static.LocalSlot()))
	{
		QueueNotice(Slot, Text);
	}
	Chat = GetWindow();
	if (Chat == none || !Chat.bIsInited)
	{
		default.Waiting = Queued(default.Waiting, LineHtml(Slot, Text));
		`log("chat: the line waits for the window",, 'CoopChat');
		return;
	}
	Flush(Chat);
	Append(Chat, LineHtml(Slot, Text));
	SyncBacking();
}

static function Append(UIMultiplayerChatManager Chat, string Html)
{
	Chat.AS_AppendText(Html);
	Remember(Html);
	`log("chat line shown in" @ Chat.Class.Name,, 'CoopChat');
}

// A line of the log: the player's co-op name, from the roster, in the player's colour.
static function string LineHtml(int Slot, string Text)
{
	return Html(class'CoopUnitFlag'.static.OwnerColor(Slot), class'CoopRoster'.static.DisplayName(Slot), Text);
}

// The line is Flash HTML: the name and the text are escaped, so "<" and "&" show as typed and a line cannot
// change the markup around it.
static function string Html(string Color, string Name, string Text)
{
	return "<font color='#" $ Color $ "'>" $ Escape(Name) $ ":" @ Escape(Text) $ "</font>";
}

static function string Escape(string Text)
{
	return Repl(Repl(Repl(Text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;");
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot;
	local string Text;

	if (Command != "CoopChat")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Text = Left(class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams), MAX_CHARS);
	if (IsOwnLine(Slot, class'CoopRole'.static.LocalSlot()))
	{
		return;   // this player's own line, forwarded back by the host: shown when it was sent
	}
	Show(Slot, Text);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
	if (RelayWanted(class'CoopRole'.static.IsGuest(), class'CoopRole'.default.ConnectedSlots.Length))
	{
		Send(Slot, Text);   // forward to the other guests
	}
}
