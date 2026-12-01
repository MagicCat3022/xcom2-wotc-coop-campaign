//---------------------------------------------------------------------------------------
//  FILE:    CoopChat.uc
//  PURPOSE: Text chat between players: "CoopChat"(slot, text). Typing opens the game's text
//           input dialog (UIInputDialog); each line shows as a notice (Notify), "<name>: text" in the
//           player's colour, and in the log; a line from another player plays the game's small-menu sound.
//           With 3-4 players the host forwards a guest's line to the other guests.
//           Opened from the Chat button in the Control box (CoopBatonPanel), the follow bar's Chat button
//           (CoopFollowBar) or, in a mission, the key H (XComInput.ini), which runs the console command CoopChat
//           (CoopTacticalController).
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopChat extends Object config(CoopCampaign);

const MAX_CHARS = 120;
const INPUT_TITLE = "Co-op chat";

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

static function OpenInput()
{
	local TInputDialogData Data;
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none)
	{
		return;
	}
	Data.strTitle = INPUT_TITLE;
	Data.iMaxChars = MAX_CHARS;
	Data.DialogType = eDialogType_SingleLine;
	Data.fnCallbackAccepted = OnTextAccepted;
	Pres.UIInputDialog(Data);
	class'CoopMenu'.static.LabelInputButtons(Pres, "Send");
}

// The chat's text input dialog on Stack; none while it is not open.
static function UIInputDialogue InputScreen(UIScreenStack Stack)
{
	local UIInputDialogue Input;

	Input = UIInputDialogue(Stack.GetFirstInstanceOf(class'UIInputDialogue'));
	if (Input != none && Input.m_kData.strTitle == INPUT_TITLE)
	{
		return Input;
	}
	return none;
}

static function OnTextAccepted(string Text)
{
	Say(Text);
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
	local XComPresentationLayerBase Pres;
	local string Line;

	Line = class'CoopRoster'.static.SlotLabel(Slot) $ ":" @ Text;
	`log("chat" @ Line,, 'CoopChat');
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres != none)
	{
		Pres.Notify(Html(class'CoopUnitFlag'.static.OwnerColor(Slot), class'CoopRoster'.static.DisplayName(Slot), Text));
	}
}

// The notice is Flash HTML: the name and the text are escaped, so "<" and "&" show as typed and a line cannot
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
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(Slot, Text);   // forward to the other guests
	}
}
