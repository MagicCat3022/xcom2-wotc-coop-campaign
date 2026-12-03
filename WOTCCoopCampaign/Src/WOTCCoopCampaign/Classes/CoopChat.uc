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
//           Opened from the Chat button in the Control box (CoopBatonPanel), the follow bar's Chat button
//           (CoopFollowBar), the mission's Chat button (UIScreenListener_CoopMenu) or, in a mission, the key H
//           (XComInput.ini), which runs the console command CoopChat (CoopTacticalController). Open opens the
//           window's input row: the player types, Enter sends, Escape closes.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopChat extends Object config(CoopCampaign);

const MAX_CHARS = 120;

const MAX_WAITING = 30;

var config bool bInited;                // config only so the default may be written
var config array<string> Waiting;       // Flash HTML lines for a window that has not loaded yet
var config bool bOpenWhenReady;         // an open request that came before the window had loaded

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
// not loaded, the request waits for it (Flush).
static function Open()
{
	local UIMultiplayerChatManager Chat;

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
		`log("chat input opened",, 'CoopChat');
	}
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
}

// A session ended (the guest stopped, the host closed its server, the main menu opened): lines and an open request
// that waited for a window belong to it and are dropped, so the next session's window neither shows them nor opens its
// row by itself.
static function Reset()
{
	default.Waiting.Length = 0;
	default.bOpenWhenReady = false;
}

// Test harness (@chatsend): the text goes into the open row's field and Enter reaches the input's raw handler as
// the engine sends it, so the window's own handler (or CoopChatKeys on the game's window) sends the line. The
// field's path in the Flash clip is not in the SDK: the first path that reads back is used and logged. False while no
// row is open.
static function bool HarnessSend(string Text)
{
	local UIMultiplayerChatManager Chat;
	local string Typed, Field;

	Chat = Find();
	if (!IsOpen(Chat))
	{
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
	Chat = GetWindow();
	if (Chat == none || !Chat.bIsInited)
	{
		default.Waiting = Queued(default.Waiting, LineHtml(Slot, Text));
		`log("chat: the line waits for the window",, 'CoopChat');
		return;
	}
	Flush(Chat);
	Append(Chat, LineHtml(Slot, Text));
}

static function Append(UIMultiplayerChatManager Chat, string Html)
{
	Chat.AS_AppendText(Html);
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
