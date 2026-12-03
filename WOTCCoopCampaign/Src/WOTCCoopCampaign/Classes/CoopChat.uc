//---------------------------------------------------------------------------------------
//  FILE:    CoopChat.uc
//  PURPOSE: Text chat between players: "CoopChat"(slot, text). The game's multiplayer chat window shows it, on the
//           Avenger and in a mission, for 2-4 players: each line reads "<name>: text" in the player's colour, the
//           name being the co-op roster's, and is in the log; a line from another player plays the game's small-menu
//           sound. With 3-4 players the host forwards a guest's line to the other guests.
//           One window per machine (two would crash the screen: each adds a raw input handler, and removing one that
//           is not the last added is a red screen). GetWindow finds the window that exists, and spawns a
//           CoopChatWindow only where there is none. A guest in a mission has the game's own window: it keeps it and
//           takes its Enter and Escape keys (TakeKeys, CoopChatKeys), so its line goes out under the co-op name.
//           Opened from the Chat button in the Control box (CoopBatonPanel), the follow bar's Chat button
//           (CoopFollowBar), the mission's Chat button (UIScreenListener_CoopMenu) or, in a mission, the key H
//           (XComInput.ini), which runs the console command CoopChat (CoopTacticalController). Open opens the
//           window's input row: the player types, Enter sends, Escape closes.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopChat extends Object config(CoopCampaign);

const MAX_CHARS = 120;

var config bool bInited;   // config only so the default may be written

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

// A machine with no window needs one; with one, it does not (a second window crashes the screen).
static function bool NeedsWindow(int Existing)
{
	return Existing <= 0;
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
// stack (a pushed screen takes the HUD's focus). None when the layer has no presentation yet.
static function UIMultiplayerChatManager GetWindow()
{
	local UIMultiplayerChatManager Chat;
	local XComPresentationLayerBase Pres;

	Chat = Find();
	if (!NeedsWindow(Chat != none ? 1 : 0))
	{
		return Chat;
	}
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.GetModalMovie() == none)
	{
		return none;
	}
	Chat = Pres.Spawn(class'CoopChatWindow', Pres);
	Chat.InitScreen(XComPlayerController(Pres.Owner), Pres.GetModalMovie());
	Pres.GetModalMovie().LoadScreen(Chat);
	`log("chat window created in the modal movie",, 'CoopChat');
	return Chat;
}

// Gets the window ready before anyone clicks Chat, so the first click opens the row at once: a guest's window, which
// the game built before the HUD, gets the co-op keys (so the game's J key sends under the co-op name too), and a machine
// with no window gets a new one. False while the presentation is not ready for a screen; the caller asks again.
static function bool Warm()
{
	local UIMultiplayerChatManager Chat;
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || !Pres.IsPresentationLayerReady())
	{
		return false;
	}
	Chat = Find();
	if (Chat == none)
	{
		return GetWindow() != none;
	}
	if (NeedsKeys(CoopChatWindow(Chat) != none))
	{
		TakeKeys(Chat);
	}
	return true;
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

// The window's input row opens: the player types and presses Enter. Opens at once, or as soon as a new window has
// loaded.
static function Open()
{
	local UIMultiplayerChatManager Chat;

	Chat = GetWindow();
	if (Chat == none)
	{
		`log("chat: no window to open",, 'CoopChat');
		return;
	}
	TakeKeys(Chat);
	if (!Chat.m_bIsActive)
	{
		Chat.OpenChat();
		`log("chat input opened",, 'CoopChat');
	}
}

// The input row is open: the player is typing a line.
static function bool IsTyping()
{
	local UIMultiplayerChatManager Chat;

	Chat = Find();
	return Chat != none && Chat.m_bIsActive;
}

// Enter in the window's row: the typed line goes out as the co-op chat's, and the row closes.
static function Submit(UIMultiplayerChatManager Chat, string Text)
{
	Chat.CloseChat();
	Say(Text);
}

// Test harness (@chatsend): Enter with this text in the open row; false while no row is open.
static function bool SendIfOpen(string Text)
{
	local UIMultiplayerChatManager Chat;

	Chat = Find();
	if (Chat == none || !Chat.m_bIsActive)
	{
		return false;
	}
	`log("chatsend" @ Text,, 'CoopChat');
	Submit(Chat, Text);
	return true;
}

// Test harness (@chatclose): Escape in the open row; false while no row is open.
static function bool CloseIfOpen()
{
	local UIMultiplayerChatManager Chat;

	Chat = Find();
	if (Chat == none || !Chat.m_bIsActive)
	{
		return false;
	}
	Chat.CloseChat();
	`log("chat input closed",, 'CoopChat');
	return true;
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
	if (Chat == none)
	{
		`log("chat: no window to show the line",, 'CoopChat');
		return;
	}
	if (CoopChatWindow(Chat) != none)
	{
		CoopChatWindow(Chat).AddHtml(LineHtml(Slot, Text));
	}
	else
	{
		Chat.AS_AppendText(LineHtml(Slot, Text));
	}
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
	Show(Slot, Text);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
	if (RelayWanted(class'CoopRole'.static.IsGuest(), class'CoopRole'.default.ConnectedSlots.Length))
	{
		Send(Slot, Text);   // forward to the other guests
	}
}
