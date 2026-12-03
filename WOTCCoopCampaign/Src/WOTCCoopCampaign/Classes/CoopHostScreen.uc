//---------------------------------------------------------------------------------------
//  FILE:    CoopHostScreen.uc
//  PURPOSE: The hosting dialog on the Avenger (CoopHostButton), in the game's framed panel (CoopPanelStyle). It shows
//           who joined ("Waiting for players" until somebody does) and one shaded row per kind of address friends enter
//           with JOIN CO-OP: same network, Tailscale, internet. Its buttons: the copy button, "Invite a Steam friend" (CoopMenu.SteamFromAvenger) and "Close".
//           The turns button switches the turns of the missions this host launches between per-player and shared
//           turns (CoopTactical.TurnModeName) and saves the choice (CoopHostSettings); a muted line under it says what
//           the chosen mode means.
//           The copy button names the address it copies, this PC's address: "Copy Tailscale address" for a Tailscale
//           one, "Copy address" for one that may belong to a virtual adapter (CoopMenu.AddressKind), "Copy same-network
//           address" otherwise. A virtual adapter's address (CoopMenu.OffersAddress), which friends cannot reach, is
//           not shown and the button is off. It reads "Copied" for 2 s after a click.
//           While the server runs over Steam sockets, Steam lines replace the address lines, and "Host by address"
//           replaces the copy button. The buttons follow the server each second (CoopMenu.SteamButtonState). A
//           button that is off says why. The game reads one address of this PC (CoopMenu.LocalAddress), not its
//           public one (that needs a web request).
//---------------------------------------------------------------------------------------
class CoopHostScreen extends UIScreen;

const BOX_W = 1000;
const BOX_H = 560;
const PAD = 40;             // the box's inset to the header, rows and buttons
const ROWS_Y = 150;         // the address rows' top, in the box
const ROW_H = 44;
const COPIED_SECONDS = 2.0;

var UIText Joined, Lines, Why, Footnote, TurnsHelp;
var array<UIText> AddressRows;
var array<UIPanel> RowShades;
var UIX2PanelHeader Header;
var UIButton FirstButton, SteamButton, TurnsButton;
var string Address;        // what the copy button copies; "" when this PC has no address but the loopback one
var string CopyLabel;      // the copy button's label
var name ShownState;       // the Steam button state on screen ('' before the first refresh)
var bool bShownSteam;      // the Steam lines are on screen
var string ShownJoined;
var int BoxX, BoxY;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local int i, Bottom;

	super.InitScreen(InitController, InitMovie, InitName);
	BoxX = (class'UIMovie'.default.UI_RES_X - BOX_W) / 2;
	BoxY = (class'UIMovie'.default.UI_RES_Y - BOX_H) / 2;
	Fill = Spawn(class'UIPanel', self).InitPanel('CoopHostFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	class'CoopPanelStyle'.static.Frame(self, 'CoopHostBox', BoxX, BoxY, BOX_W, BOX_H);
	Header = class'CoopPanelStyle'.static.Header(self, 'CoopHostTitle', "HOSTING CO-OP", HeaderLabel(UsesSteam()), BoxX + PAD, BoxY + 20, BOX_W - 2 * PAD);

	Joined = Spawn(class'UIText', self).InitText('CoopHostJoined');
	Joined.SetPosition(BoxX + PAD, BoxY + 110);
	Joined.SetWidth(BOX_W - 2 * PAD);
	// the address rows: three lines, every other one shaded; the Steam lines use Lines in their place
	for (i = 0; i < 3; i++)
	{
		if (i % 2 == 0)
		{
			RowShades.AddItem(class'CoopPanelStyle'.static.ShadeRow(self, name("CoopHostShade" $ i), BoxX + PAD, BoxY + ROWS_Y + i * ROW_H,
				BOX_W - 2 * PAD, ROW_H));
		}
		AddressRows.AddItem(Spawn(class'UIText', self).InitText(name("CoopHostRow" $ i)));
		AddressRows[i].SetPosition(BoxX + PAD + 16, BoxY + ROWS_Y + i * ROW_H + 9);
		AddressRows[i].SetWidth(BOX_W - 2 * PAD - 32);
	}
	Lines = Spawn(class'UIText', self).InitText('CoopHostLines');
	Lines.SetPosition(BoxX + PAD + 16, BoxY + ROWS_Y);
	Lines.SetWidth(BOX_W - 2 * PAD - 32);
	Footnote = Spawn(class'UIText', self).InitText('CoopHostFootnote');
	Footnote.SetPosition(BoxX + PAD, BoxY + ROWS_Y + 3 * ROW_H + 10);
	Footnote.SetWidth(BOX_W - 2 * PAD);

	// the mission turns: the button, then what the chosen mode means
	TurnsButton = Spawn(class'UIButton', self);
	TurnsButton.InitButton('CoopHostTurns', TurnsLabel(), OnTurnsClicked);
	TurnsButton.SetPosition(BoxX + PAD, BoxY + 330);
	TurnsHelp = Spawn(class'UIText', self).InitText('CoopHostTurnsHelp');
	TurnsHelp.SetPosition(BoxX + PAD + 4, BoxY + 370);
	TurnsHelp.SetWidth(BOX_W - 2 * PAD);
	TurnsHelp.SetHTMLText(TurnsHelpHtml());

	Bottom = BoxY + BOX_H - 120;
	FirstButton = Spawn(class'UIButton', self);
	FirstButton.InitButton('CoopHostFirst', "", OnFirstClicked);
	FirstButton.SetPosition(BoxX + PAD, Bottom);
	SteamButton = Spawn(class'UIButton', self);
	SteamButton.InitButton('CoopHostSteam', "Invite a Steam friend", OnSteamClicked);
	SteamButton.SetPosition(BoxX + 400, Bottom);
	Spawn(class'UIButton', self).InitButton('CoopHostClose', "Close", OnCloseClicked).SetPosition(BoxX + BOX_W - PAD - 160, Bottom);
	Why = Spawn(class'UIText', self).InitText('CoopHostWhy');
	Why.SetPosition(BoxX + PAD, Bottom + 50);
	Why.SetWidth(BOX_W - 2 * PAD);

	Refresh();
	SetTimer(1.0, true, nameof(Refresh));
}

simulated function Refresh()
{
	local name Button;
	local bool bSteam;
	local string Text;

	bSteam = UsesSteam();
	if (ShownState == '' || bSteam != bShownSteam)
	{
		bShownSteam = bSteam;
		ShowLines();
	}
	Text = JoinedText();
	if (Text != ShownJoined)
	{
		ShownJoined = Text;
		Joined.SetHTMLText(class'CoopPanelStyle'.static.Styled(Text, 22, "FFFFFF"));
	}
	Button = class'CoopMenu'.static.CurrentSteamButtonState();
	if (Button == ShownState)
	{
		return;
	}
	ShownState = Button;
	// SetDisabled makes a new tooltip each call, so the buttons change only with the state.
	SteamButton.SetVisible(Button != 'Hidden');
	SteamButton.SetDisabled(Button != 'Invite' && Button != 'Switch', WhyOff(Button));
	if (bShownSteam)
	{
		FirstButton.SetDisabled(Button != 'Invite', WhyOff(Button));
	}
	Text = WhyOff(Button);
	Why.SetHTMLText(Text == "" ? "" : class'CoopPanelStyle'.static.Styled(Text, 18, "BFBFBF"));
	`log("host dialog: Steam button" @ Button,, 'CoopMenu');
}

// "Waiting for players" until a guest joins, then the players who joined.
static function string JoinedText()
{
	local string Text;
	local int Slot;

	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		Text $= (Text == "" ? "Joined: " : ", ") $ class'CoopRoster'.static.DisplayName(Slot);
	}
	return Text == "" ? "Waiting for players" : Text;
}

// Why the Steam button (or, over Steam, "Host by address") is off; "" while it is on.
static function string WhyOff(name Button)
{
	switch (Button)
	{
	case 'Starting':
		return "Steam is starting the session.";
	case 'AddressBusy':
		return "Players joined by address. One server runs at a time: Steam invites open once nobody is connected.";
	case 'SteamFull':
		return "A Steam invite takes one friend. A group of 3 or 4 hosts by address, before anyone joins.";
	}
	return "";
}

// The dialog shows the Steam invite's lines, not the addresses.
static function bool UsesSteam()
{
	return class'CoopLink'.default.bHostSteam && (class'CoopMenu'.static.IsHosting() || class'CoopSteamJoin'.default.bStarting);
}

static function string HeaderLabel(bool bSteam)
{
	return bSteam ? "Your friend accepts your Steam invite and joins this campaign."
		: "Friends click JOIN CO-OP on the main menu and enter one of these addresses.";
}

simulated function ShowLines()
{
	local string Here, Kind, Port, OnNetwork, OnTailscale, CopyOff;

	ShowAddressRows(!bShownSteam);
	if (bShownSteam)
	{
		FirstButton.SetText("Host by address");
		Address = "";
		class'CoopPanelStyle'.static.SetHeaderText(Header, "HOSTING CO-OP", HeaderLabel(true));
		Lines.SetHTMLText(Para("A Steam invite takes one friend. For 3 or 4 players, click Host by address before anyone joins."));
		`log("host dialog: Steam",, 'CoopMenu');
		return;
	}
	Here = class'CoopMenu'.static.LocalAddress();
	Kind = class'CoopMenu'.static.AddressKind(Here);
	Port = string(class'CoopLink'.default.HostPort);
	Address = Here == "" ? "" : Here $ ":" $ Port;
	OnNetwork = "this PC's IPv4 address, port " $ Port;
	OnTailscale = "this PC's 100.x address, port " $ Port;
	CopyLabel = "Copy same-network address";
	CopyOff = Here == "" ? "The game found no address of this PC." : "";
	if (Kind == "tailscale")
	{
		OnTailscale = Address;
		CopyLabel = "Copy Tailscale address";
	}
	else if (!class'CoopMenu'.static.OffersAddress(Kind))
	{
		// friends cannot reach it: the line and the button do not offer it
		Address = "";
		OnNetwork = "your Wi-Fi or Ethernet IPv4 address (ipconfig), port " $ Port;
		CopyOff = "The game found only " $ Here $ ", the address of a virtual adapter (WSL, Hyper-V, VirtualBox).";
		CopyLabel = "Copy address";
	}
	else if (Kind == "maybe virtual")
	{
		OnNetwork = Address $ ", or your Wi-Fi or Ethernet address (ipconfig)";
		CopyLabel = "Copy address";
	}
	else if (Here != "")
	{
		OnNetwork = Address;
	}
	FirstButton.SetText(CopyLabel);
	FirstButton.SetDisabled(Address == "", CopyOff);
	class'CoopPanelStyle'.static.SetHeaderText(Header, "HOSTING CO-OP", HeaderLabel(false));
	AddressRows[0].SetHTMLText(Row("Same network:", OnNetwork));
	AddressRows[1].SetHTMLText(Row("Tailscale:", OnTailscale));
	AddressRows[2].SetHTMLText(Row("Internet:", "your public IP, port " $ Port $ ", with UDP port " $ Port $ " forwarded to this PC"));
	Footnote.SetHTMLText(class'CoopPanelStyle'.static.Styled("The player's guide explains the port forward and Tailscale.", 18, "BFBFBF"));
	`log("host dialog: address" @ (Here != "" ? Here : "unknown") @ "(" $ Kind $ ") port" @ Port,, 'CoopMenu');
}

// The address rows and the footnote show for the address lines; the Steam lines (Lines) take their place.
simulated function ShowAddressRows(bool bShow)
{
	local UIPanel Shade;
	local UIText Row;

	foreach AddressRows(Row)
	{
		Row.SetVisible(bShow);
	}
	foreach RowShades(Shade)
	{
		Shade.SetVisible(bShow);
	}
	Footnote.SetVisible(bShow);
	Lines.SetVisible(!bShow);
}

static function string Para(string Text)
{
	return class'CoopPanelStyle'.static.Styled(Text, 20, "E0E0E0");
}

// One address row: the kind of address in bold, then where friends enter it.
static function string Row(string Kind, string Text)
{
	return class'CoopPanelStyle'.static.Styled("<b>" $ Kind $ "</b> " $ Text, 20, "E0E0E0");
}

simulated function OnFirstClicked(UIButton Button)
{
	if (bShownSteam)
	{
		class'CoopMenu'.static.HostFromAvenger();
	}
	else if (Address != "")
	{
		GetALocalPlayerController().CopyToClipboard(Address);
		`log("host dialog: copied" @ Address,, 'CoopMenu');
		ShowCopied();
	}
}

simulated function ShowCopied()
{
	FirstButton.SetText("Copied");
	SetTimer(COPIED_SECONDS, false, nameof(ShowCopyLabel));
}

simulated function ShowCopyLabel()
{
	if (!bShownSteam)
	{
		FirstButton.SetText(CopyLabel);
	}
}

simulated function OnSteamClicked(UIButton Button)
{
	class'CoopMenu'.static.SteamFromAvenger();
}

static function string TurnsLabel()
{
	return (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "Mission turns: shared (experimental)" : "Mission turns: each player";
}

// What the chosen mission turns mean, in a muted line under the button.
static function string TurnsHelpHtml()
{
	return class'CoopPanelStyle'.static.Styled(TurnsHelpText(), 18, "BFBFBF");
}

static function string TurnsHelpText()
{
	return (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "Shared (experimental): everyone acts in one turn. Click the button to switch."
		: "Each player: the players take their turns one after another. Click the button to switch.";
}

simulated function OnTurnsClicked(UIButton Button)
{
	class'CoopHostSettings'.default.TurnMode = (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "PerPlayer" : "Shared";
	class'CoopHostSettings'.static.StaticSaveConfig();
	TurnsButton.SetText(TurnsLabel());
	TurnsHelp.SetHTMLText(TurnsHelpHtml());
	`log("host dialog: mission turns" @ class'CoopHostSettings'.default.TurnMode,, 'CoopMenu');
}

simulated function OnCloseClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg)
		&& (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
			|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN))
	{
		CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
}
