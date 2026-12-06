//---------------------------------------------------------------------------------------
//  FILE:    CoopHostScreen.uc
//  PURPOSE: The hosting dialog (CoopMenu.OpenHostScreen: the co-op screen's Host co-op and "Address and mission turns",
//           the co-op panel's "Host address", and by itself in a co-op campaign's first mission and after a co-op save
//           loads: CoopLink), in the game's framed panel (CoopPanelStyle). It shows
//           who joined ("Waiting for players" until somebody does) and one two-column row per kind of address friends
//           enter with JOIN CO-OP (a list of the game's rows: the kind in muted text at the left, the address at the
//           right): same network, Tailscale, internet. A kind this PC has no address for reads "not found" in grey (the
//           internet row, whose address the game cannot see, "your public IP"); a line under the rows says how to find
//           it. Its buttons: the copy button, "Invite a Steam friend" (CoopMenu.SteamFromAvenger) and "Close".
//           The panel is as tall as what it shows: a line under the buttons that says why one is off (WhyOff) makes it
//           taller while it shows.
//           The mission turns are one spinner row, "Mission turns < Each player >": left and right (arrow keys, the
//           pad's D-pad, a click on an arrow) switch the turns of the missions this host launches between per-player and
//           shared turns (CoopTactical.TurnModeName) and save the choice (CoopHostSettings); a muted line under it says
//           what the chosen mode means.
//           The copy button names the address it copies, this PC's address: "Copy Tailscale address" for a Tailscale
//           one, "Copy address" for one that may belong to a virtual adapter (CoopMenu.AddressKind), "Copy same-network
//           address" otherwise. A virtual adapter's address (CoopMenu.OffersAddress), which friends cannot reach, is
//           not shown and the button is off. It reads "Copied" for 2 s after a click.
//           While the server runs over Steam sockets, Steam lines replace the address rows, and "Host by address"
//           replaces the copy button. The buttons follow the server each second (CoopMenu.SteamButtonState). A
//           button that is off says why. The game reads one address of this PC (CoopMenu.LocalAddress), not its
//           public one (that needs a web request).
//           The gallery (CoopGallerySteps) sets pretend addresses for the three rows (TestNetwork, TestTailscale,
//           TestInternet) to show what a PC with all of them gives.
//---------------------------------------------------------------------------------------
class CoopHostScreen extends UIScreen config(CoopCampaign);

const BOX_W = 1000;
const BOX_H = 486;          // as the content is: the title, the address rows, their notes, the turns, the buttons
const WHY_H = 38;           // what the line under the buttons adds
const PAD = 40;             // the box's inset to the header, rows and buttons
const ROWS_Y = 150;         // the address list's top, in the box
const ADDRESS_ROWS = 3;
const NOTE_Y = 280;         // the notes under the address rows
const TURNS_Y = 338;        // the turns row's top, in the box
const BUTTONS_Y = 430;
const COPIED_SECONDS = 2.0;

var config string TestNetwork, TestTailscale, TestInternet;   // gallery: pretend addresses, "" in normal play

var UIText Joined, Lines, Why, Footnote, TurnsHelp;
var UIList AddressList, TurnsList;
var array<CoopListRow> AddressRows;
var CoopListRow TurnsRow;
var UIX2PanelHeader Header;
var UIBGBox BoxFrame;
var UIButton FirstButton, SteamButton;
var string Address;        // what the copy button copies; "" when this PC has no address friends can use
var string CopyLabel;      // the copy button's label
var name ShownState;       // the Steam button state on screen ('' before the first refresh)
var bool bShownSteam;      // the Steam lines are on screen
var string ShownJoined;
var int BoxX, BoxY;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local int i;

	super.InitScreen(InitController, InitMovie, InitName);
	BoxX = (class'UIMovie'.default.UI_RES_X - BOX_W) / 2;
	BoxY = (class'UIMovie'.default.UI_RES_Y - BOX_H) / 2;
	Fill = Spawn(class'UIPanel', self).InitPanel('CoopHostFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	BoxFrame = class'CoopPanelStyle'.static.Frame(self, 'CoopHostBox', BoxX, BoxY, BOX_W, BOX_H);
	Header = class'CoopPanelStyle'.static.Header(self, 'CoopHostTitle', "HOSTING CO-OP", HeaderLabel(UsesSteam()), BoxX + PAD, BoxY + 20, BOX_W - 2 * PAD);

	Joined = Spawn(class'UIText', self).InitText('CoopHostJoined');
	Joined.SetPosition(BoxX + PAD, BoxY + 110);
	Joined.SetWidth(BOX_W - 2 * PAD);
	// the address rows: three lines in one list; the Steam lines use Lines in their place
	AddressList = class'CoopPanelStyle'.static.NewList(self, 'CoopHostAddresses', BoxX + PAD, BoxY + ROWS_Y, BOX_W - 2 * PAD, ADDRESS_ROWS);
	for (i = 0; i < ADDRESS_ROWS; i++)
	{
		AddressRows.AddItem(class'CoopPanelStyle'.static.NewRow(AddressList, name("CoopHostRow" $ i)));
	}
	Lines = Spawn(class'UIText', self).InitText('CoopHostLines');
	Lines.SetPosition(BoxX + PAD + 16, BoxY + ROWS_Y);
	Lines.SetWidth(BOX_W - 2 * PAD - 32);
	Footnote = Spawn(class'UIText', self).InitText('CoopHostFootnote');
	Footnote.SetPosition(BoxX + PAD, BoxY + NOTE_Y);
	Footnote.SetWidth(BOX_W - 2 * PAD);

	// the mission turns: a spinner row, then what the chosen mode means
	TurnsList = class'CoopPanelStyle'.static.NewList(self, 'CoopHostTurnsList', BoxX + PAD, BoxY + TURNS_Y, BOX_W - 2 * PAD, 1);
	TurnsRow = class'CoopPanelStyle'.static.NewRow(TurnsList, 'CoopHostTurns');
	TurnsRow.UpdateDataSpinner("Mission turns", TurnsValue(), OnTurnsChanged);
	TurnsList.SetSelectedIndex(0, true);
	TurnsHelp = Spawn(class'UIText', self).InitText('CoopHostTurnsHelp');
	TurnsHelp.SetPosition(BoxX + PAD + 4, BoxY + TURNS_Y + class'CoopPanelStyle'.const.LIST_ROW_H + 6);
	TurnsHelp.SetWidth(BOX_W - 2 * PAD);
	TurnsHelp.SetHTMLText(TurnsHelpHtml());

	FirstButton = Spawn(class'UIButton', self);
	FirstButton.InitButton('CoopHostFirst', "", OnFirstClicked);
	FirstButton.SetPosition(BoxX + PAD, BoxY + BUTTONS_Y);
	SteamButton = Spawn(class'UIButton', self);
	SteamButton.InitButton('CoopHostSteam', "Invite a Steam friend", OnSteamClicked);
	SteamButton.SetPosition(BoxX + 400, BoxY + BUTTONS_Y);
	Spawn(class'UIButton', self).InitButton('CoopHostClose', "Close", OnCloseClicked).SetPosition(BoxX + BOX_W - PAD - 160, BoxY + BUTTONS_Y);
	Why = Spawn(class'UIText', self).InitText('CoopHostWhy');
	Why.SetPosition(BoxX + PAD, BoxY + BUTTONS_Y + 40);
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
	BoxFrame.SetSize(BOX_W, BOX_H + (Text == "" ? 0 : WHY_H));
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

// Address with the port, as a friend types it: an IPv6 address goes in brackets, "[2001:db8::1]:7778".
static function string WithPort(string Host, string Port)
{
	return (InStr(Host, ":") != INDEX_NONE ? "[" $ Host $ "]" : Host) $ ":" $ Port;
}

simulated function ShowLines()
{
	local string Here, Kind, Port, Network, Tailscale, Internet, CopyOff, Hints;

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
	CopyOff = Here == "" ? "The game found no address of this PC." : "";
	CopyLabel = "Copy address";
	if (Here == "")
	{
		Kind = "none";
	}
	else if (Kind == "tailscale")
	{
		Tailscale = Here;
	}
	else if (!class'CoopMenu'.static.OffersAddress(Kind))
	{
		// friends cannot reach it: the row and the button do not offer it
		CopyOff = "The game found only " $ Here $ ", the address of a virtual adapter (WSL, Hyper-V, VirtualBox).";
	}
	else
	{
		Network = Here;
	}
	// the gallery's pretend addresses
	if (default.TestNetwork != "" || default.TestTailscale != "" || default.TestInternet != "")
	{
		Network = default.TestNetwork;
		Tailscale = default.TestTailscale;
		Internet = default.TestInternet;
		Kind = Network != "" ? "network" : "none";
		CopyOff = "";
	}
	Address = "";
	if (Network != "")
	{
		Address = WithPort(Network, Port);
		CopyLabel = Kind == "maybe virtual" ? "Copy address" : "Copy same-network address";
	}
	else if (Tailscale != "")
	{
		Address = WithPort(Tailscale, Port);
		CopyLabel = "Copy Tailscale address";
	}
	FirstButton.SetText(CopyLabel);
	FirstButton.SetDisabled(Address == "", CopyOff);
	class'CoopPanelStyle'.static.SetHeaderText(Header, "HOSTING CO-OP", HeaderLabel(false));
	ShowRow(0, "Same network", Network, Port, "not found", Kind == "maybe virtual" ? "  or your Wi-Fi or Ethernet address (ipconfig)" : "");
	ShowRow(1, "Tailscale", Tailscale, Port, "not found", "");
	ShowRow(2, "Internet", Internet, Port, "your public IP", "");
	if (Network == "")
	{
		Hints $= "Same network: your Wi-Fi or Ethernet IPv4 address, from ipconfig.  ";
	}
	if (Internet == "")
	{
		Hints $= "Internet: your public IP, with UDP port " $ Port $ " forwarded to this PC.";
	}
	Footnote.SetHTMLText(class'CoopPanelStyle'.static.Styled((Hints == "" ? "" : Hints $ "<br/>")
		$ "The player's guide explains the port forward and Tailscale.", 18, "BFBFBF"));
	`log("host dialog: address" @ (Here != "" ? Here : "unknown") @ "(" $ Kind $ ") port" @ Port,, 'CoopMenu');
}

// The address list and the footnote show for the address rows; the Steam lines (Lines) take their place.
simulated function ShowAddressRows(bool bShow)
{
	if (bShow)
	{
		AddressList.Show();
	}
	else
	{
		AddressList.Hide();
	}
	Footnote.SetVisible(bShow);
	Lines.SetVisible(!bShow);
}

static function string Para(string Text)
{
	return class'CoopPanelStyle'.static.Styled(Text, 20, "E0E0E0");
}

// A row's label: muted, at the left.
static function string Muted(string Text)
{
	return class'CoopPanelStyle'.static.Styled(Text, 20, "9E9E9E");
}

// What an address row reads at the right: the address Host with its port, bright, then Note in small grey print; Missing
// in grey when this PC has none ("not found").
static function string RowValue(string Host, string Port, string Missing, string Note)
{
	if (Host == "")
	{
		return class'CoopPanelStyle'.static.Styled(Missing, 20, class'CoopPanelStyle'.const.NOTE_COLOUR);
	}
	return class'CoopPanelStyle'.static.Styled(WithPort(Host, Port), 20, "FFFFFF")
		$ (Note == "" ? "" : class'CoopPanelStyle'.static.Styled(Note, 16, class'CoopPanelStyle'.const.NOTE_COLOUR));
}

// One address row: the kind of address, muted, then where friends enter it, bright.
simulated function ShowRow(int Index, string Kind, string Host, string Port, string Missing, string Note)
{
	AddressRows[Index].ShowValue(Muted(Kind), RowValue(Host, Port, Missing, Note));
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

// What the turns spinner reads.
static function string TurnsValue()
{
	return (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "Shared" : "Each player";
}

// What the chosen mission turns mean, in a muted line under the spinner.
static function string TurnsHelpHtml()
{
	return class'CoopPanelStyle'.static.Styled(TurnsHelpText(), 18, "BFBFBF");
}

static function string TurnsHelpText()
{
	return (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "Shared (experimental): everyone acts in one turn."
		: "Each player: the players take their turns one after another.";
}

// Either arrow of the spinner switches between the two modes.
simulated function OnTurnsChanged(UIListItemSpinner Spinner, int Direction)
{
	class'CoopHostSettings'.default.TurnMode = (class'CoopTactical'.static.TurnModeName() ~= "Shared") ? "PerPlayer" : "Shared";
	class'CoopHostSettings'.static.StaticSaveConfig();
	Spinner.SetValue(TurnsValue());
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
	// the turns spinner takes the arrows, as the game's own list screens forward them to the selected row
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg) && TurnsRow.OnUnrealCommand(cmd, arg))
	{
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
	bAlwaysTick = true;     // the co-op screen opens it over the pause menu, which pauses the world: Refresh's timer
}
