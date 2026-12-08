//---------------------------------------------------------------------------------------
//  FILE:    CoopMenu.uc
//  PURPOSE: What the co-op buttons and the co-op screen's actions do (UIScreenListener_CoopMenu, CoopLobbyScreen) and
//           the status line.
//           Host (the co-op screen's "Host co-op", from the pause menu's Co-op item): give the campaign its co-op object
//             if it has none (two players, default squad split), open the server for direct IP on CoopLink.DefaultPort,
//             and show the hosting dialog (CoopHostScreen): the addresses friends join at, and "Invite a Steam friend",
//             which hosts over Steam sockets instead (CoopSteamJoin). One server runs at a time: either button
//             switches the server only while nobody is connected (SteamButtonState). Once hosting, the co-op screen's
//             "Address and mission turns" and the co-op panel's "Host address" open the dialog again.
//             Guests that join get the campaign and enter the Avenger by themselves.
//           Join (main menu "JOIN CO-OP"): the hosts this player joined before (CoopJoinScreen), or, with none,
//             a text dialog for the host's address ("1.2.3.4" or "1.2.3.4:7778"); then CoopLink.GuestConnect. Text
//             that is no such address opens a dialog with an example, then the text dialog again with that text.
//---------------------------------------------------------------------------------------
class CoopMenu extends Object config(CoopCampaign) dependson(CoopGuestMemory);

var string Typed;      // the address dialog's text that was no address, for the dialog when it opens again
var config bool bShowDebugTools;      // the co-op screen offers the host's debug actions (Get guests' logs)
var config string TestLocalAddress;    // test hook (@localaddress): LocalAddress's answer; "" in normal play

static function bool IsHosting()
{
	return `XCOMNETMANAGER.HasServerConnection();
}

// A server is open, starting, or reopens by itself after a mission's build or after the return to the Avenger: a Host
// would open a second one.
static function bool ServerOpenOrPending()
{
	return IsHosting() || class'CoopSteamJoin'.default.bStarting || class'CoopLink'.default.bReopenAfterReturn
		|| class'CoopLink'.default.bReopenPending;
}

// Players on this host's server, or coming back to it after a mission (the server reopens a few seconds after
// the Avenger loads); a connection that has not logged in yet counts too.
static function int Players()
{
	return `XCOMNETMANAGER.Connections.Length
		+ (class'CoopLink'.default.bReopenAfterReturn ? class'CoopLink'.default.MissionSlots.Length : 0);
}

// Host by direct IP (the co-op screen's "Host co-op", the hosting dialog's "Host by address", @hostcoop, a load of a
// co-op save). A server over Steam sockets with nobody connected closes first. A machine that lacks what co-op needs
// hosts nothing and the campaign stays as it was (CoopRequirements).
static function HostFromAvenger()
{
	if (class'CoopRole'.static.IsGuest() || class'CoopSteamJoin'.default.bStarting)
	{
		return;
	}
	if (class'CoopRequirements'.static.Refuse("host"))
	{
		return;
	}
	if (IsHosting())
	{
		if (!class'CoopLink'.default.bHostSteam || Players() > 0)
		{
			return;
		}
		class'CoopLink'.static.HostClose();
	}
	StartCoop();
	`log("host: hosting for direct IP on port" @ class'CoopLink'.default.DefaultPort,, 'CoopMenu');
	class'CoopLink'.static.HostOpen(class'CoopLink'.default.DefaultPort);
}

// The co-op screen's "Host co-op" (CoopLobbyScreen), and a campaign started with the co-op box that skipped its first
// mission (CoopNewCampaign.HostOnAvenger): host for direct IP unless a server is up or on its way, then show the
// hosting dialog.
static function HostAndShow()
{
	if (!ServerOpenOrPending())
	{
		HostFromAvenger();
	}
	if (ServerOpenOrPending())
	{
		OpenHostScreen();
	}
}

// The campaign becomes a co-op one, if it is not one yet.
static function StartCoop()
{
	local XComGameState NewGameState;
	local XComGameState_CoopCampaign Coop;

	if (!class'CoopRole'.static.CoopActive())
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: start hosting");
		Coop = class'XComGameState_CoopCampaign'.static.GetForChange(NewGameState);
		Coop.SetDefaultSquadSplit(class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission());
		if (class'CoopSession'.static.InTactical())
		{
			// the mission began without the object (X2EventListener_CoopCampaign.OnTacticalBeginPlay writes the mode)
			Coop.TurnMode = class'CoopTactical'.static.ConfiguredTurnMode();
			`log("turn mode of this mission:" @ (Coop.TurnMode == class'XComGameState_CoopCampaign'.const.TURNS_SHARED ? "shared" : "per player")
				@ "(the mission becomes a co-op one)",, 'CoopMenu');
		}
		`GAMERULES.SubmitGameState(NewGameState);
		`log("host: this campaign is now a co-op campaign:" @ Coop.Describe(),, 'CoopMenu');
	}
	class'CoopSaveTags'.static.NoteThisCampaign();
}

// What the hosting dialog's "Invite a Steam friend" does, from the facts a click depends on:
//   'Hidden': Steam invites are off or Steam does not run;
//   'Starting': a Steam session is starting: off until its server opens;
//   'Switch': the server (or none) is for direct IP and nobody is connected: host over Steam sockets instead;
//   'Invite': the server is over Steam sockets and nobody is connected: Steam's invite window again;
//   'AddressBusy': players joined by address: off, since switching would drop them;
//   'SteamFull': a friend joined over Steam: off, since the game's Steam lobby holds 2 members.
static function name SteamButtonState(bool bSteamReady, bool bStarting, bool bSteamServer, int PlayerCount)
{
	if (!bSteamReady)
	{
		return 'Hidden';
	}
	if (bStarting)
	{
		return 'Starting';
	}
	if (PlayerCount > 0)
	{
		return bSteamServer ? 'SteamFull' : 'AddressBusy';
	}
	return bSteamServer ? 'Invite' : 'Switch';
}

static function name CurrentSteamButtonState()
{
	return SteamButtonState(class'CoopSteamJoin'.default.bSteamInvites && class'CoopSteamJoin'.static.SteamReady(),
		class'CoopSteamJoin'.default.bStarting, IsHosting() && class'CoopLink'.default.bHostSteam, Players());
}

// "Invite a Steam friend" on the hosting dialog.
static function SteamFromAvenger()
{
	local name Button;

	if (class'CoopRole'.static.IsGuest())
	{
		return;
	}
	Button = CurrentSteamButtonState();
	`log("host: Steam button:" @ Button,, 'CoopMenu');
	if (Button == 'Invite')
	{
		class'CoopSteamJoin'.static.ShowInvite();
	}
	else if (Button == 'Switch')
	{
		class'CoopLink'.static.HostClose();
		StartCoop();
		class'CoopSteamJoin'.static.HostSteam(false);
	}
}

// The hosting dialog, unless it is open.
static function OpenHostScreen()
{
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack.IsInStack(class'CoopHostScreen'))
	{
		return;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopHostScreen', Pres));
}

static function OpenJoinDialog()
{
	local array<CoopGuestMemory.RecentHost> Recent;
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	Recent = class'CoopGuestMemory'.static.RecentHosts();
	if (Pres == none || Recent.Length == 0)
	{
		OpenAddressDialog();
		return;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopJoinScreen', Pres));
}

// Text: the text the dialog opens with ("" = the address joined last).
static function OpenAddressDialog(optional string Text)
{
	local TInputDialogData Data;
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none)
	{
		return;
	}
	Data.strTitle = "Host address (IP or IP:port)";
	Data.iMaxChars = 40;
	Data.strInputBoxText = Text != "" ? Text : class'CoopLink'.default.GuestHost;
	Data.DialogType = eDialogType_SingleLine;
	Data.fnCallbackAccepted = OnJoinAddress;
	Pres.UIInputDialog(Data);
	LabelInputButtons(Pres, "Join");
}

// The open text dialog's buttons in the mod's style, "Cancel" and Accept, for the game's CANCEL and CONFIRM
// (UIInputDialogue.InitScreen puts those on its NavHelp; with Steam's controller input the dialog has no NavHelp).
static function LabelInputButtons(XComPresentationLayerBase Pres, string Accept)
{
	local UIInputDialogue Input;
	local bool bPad;

	Input = UIInputDialogue(Pres.ScreenStack.GetFirstInstanceOf(class'UIInputDialogue'));
	if (Input == none || Input.NavHelp == none)
	{
		return;
	}
	bPad = `ISCONTROLLERACTIVE;
	Input.NavHelp.ClearButtonHelp();
	Input.NavHelp.AddLeftHelp("Cancel", bPad ? class'UIUtilities_Input'.static.GetBackButtonIcon() : "", Input.OnMouseCancel);
	Input.NavHelp.AddRightHelp(Accept, bPad ? class'UIUtilities_Input'.static.GetAdvanceButtonIcon() : "",
		Input.OnMouseAccept);
}

static function OnJoinAddress(string Text)
{
	local TDialogueBoxData Data;
	local CoopMenu Menu;
	local string Host;
	local int Port;

	if (!ParseAddress(Text, Host, Port))
	{
		`log("join: not an IPv4 address:" @ Text,, 'CoopMenu');
		Menu = new class'CoopMenu';
		Menu.Typed = Text;
		Data.eType = eDialog_Warning;
		Data.strTitle = "Host address";
		Data.strText = "That is not an IP address. Example: 192.168.1.20:" $ class'CoopLink'.default.DefaultPort;
		Data.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
		Data.fnCallback = Menu.OnBadAddressClosed;
		`PRESBASE.UIRaiseDialog(Data);
		return;
	}
	`log("join: connecting to" @ Host $ ":" $ Port,, 'CoopMenu');
	class'CoopLink'.static.GuestConnect(Host, Port);
}

function OnBadAddressClosed(Name eAction)
{
	OpenAddressDialog(Typed);
}

// "1.2.3.4" or "1.2.3.4:7778", spaces ignored: the host's dotted IPv4 address, and the port (DefaultPort when the text
// names none). False for any other text: a host name, an octet above 255, a port outside 1-65535.
static function bool ParseAddress(string Text, out string Host, out int Port)
{
	local array<string> Parts, Octets;
	local string Octet;

	Parts = SplitString(Repl(Text, " ", ""), ":", false);
	if (Parts.Length == 0 || Parts.Length > 2)
	{
		return false;
	}
	Octets = SplitString(Parts[0], ".", false);    // into a local first: ".Length" of a call's result read wrong (0)
	if (Octets.Length != 4)
	{
		return false;
	}
	foreach Octets(Octet)
	{
		if (!DecimalUpTo(Octet, 255))
		{
			return false;
		}
	}
	Port = class'CoopLink'.default.DefaultPort;
	if (Parts.Length == 2)
	{
		if (!DecimalUpTo(Parts[1], 65535) || int(Parts[1]) == 0)
		{
			return false;
		}
		Port = int(Parts[1]);
	}
	Host = Parts[0];
	return true;
}

// Text is one to five decimal digits, and its value is Max or less.
static function bool DecimalUpTo(string Text, int Max)
{
	local int i;

	if (Len(Text) == 0 || Len(Text) > 5)
	{
		return false;
	}
	for (i = 0; i < Len(Text); i++)
	{
		if (InStr("0123456789", Mid(Text, i, 1)) == INDEX_NONE)
		{
			return false;
		}
	}
	return int(Text) <= Max;
}

// This PC's IPv4 address as the engine picks it (UE3's local host address: the first address of the PC's name), ""
// when it has none but the loopback one. The engine lists no other address: on a PC with WSL or Hyper-V the first
// one is often the virtual adapter's (AddressKind).
static function string LocalAddress()
{
	local InternetLink Link;
	local InternetLink.IpAddr Addr;
	local string Text;

	if (default.TestLocalAddress != "")
	{
		return default.TestLocalAddress;
	}
	Link = class'WorldInfo'.static.GetWorldInfo().Spawn(class'InternetLink');
	if (Link == none)
	{
		return "";
	}
	Link.GetLocalIP(Addr);
	Text = Link.IpAddrToString(Addr);
	Link.Destroy();
	Text = Left(Text, InStr(Text $ ":", ":"));
	return (Text == "0.0.0.0" || Left(Text, 4) == "127.") ? "" : Text;
}

// What an IPv4 address likely is: "tailscale" (Tailscale gives each PC an address in 100.64.0.0/10), "virtual" (the
// PC's side of a network it hosts, which friends cannot reach: an address in 172.16.0.0/12 ending in .1, where WSL,
// Hyper-V and Docker put their adapters, or one in 192.168.56.0/24, VirtualBox's host-only network), "maybe virtual"
// (another address in 172.16.0.0/12; another private address ending in .1, which can be a virtual adapter or a real
// PC: a Mobile Hotspot's 192.168.137.1, a PC under a .254 router, a VPN server; a PC without a network address takes
// one in 169.254.0.0/16), else "network".
static function string AddressKind(string Address)
{
	local array<string> Octets;
	local int First, Second;
	local bool bDockerRange;

	Octets = SplitString(Address, ".", true);
	if (Octets.Length != 4)
	{
		return "network";
	}
	First = int(Octets[0]);
	Second = int(Octets[1]);
	if (First == 100 && Second >= 64 && Second < 128)
	{
		return "tailscale";
	}
	bDockerRange = First == 172 && Second >= 16 && Second < 32;
	if ((bDockerRange && Octets[3] == "1") || (First == 192 && Second == 168 && Octets[2] == "56"))
	{
		return "virtual";
	}
	if (bDockerRange || (First == 169 && Second == 254)
		|| (Octets[3] == "1" && (First == 10 || (First == 192 && Second == 168))))
	{
		return "maybe virtual";
	}
	return "network";
}

// Whether the host dialog offers an address of this kind (AddressKind): it shows it and its copy button copies it.
static function bool OffersAddress(string Kind)
{
	return Kind != "virtual";
}

// One line for the status panel; "" hides it.
static function string StatusText()
{
	local int Slot;
	local string S;

	// before IsGuest: each reconnect attempt opens a client connection for a moment. The loading overlay
	// (CoopLoadingScreen) covers a reconnecting guest's main menu and names what it waits for.
	if (class'CoopLink'.default.bReconnecting)
	{
		return "";
	}
	if (class'CoopRole'.static.IsGuest())
	{
		if (class'CoopRole'.default.AssignedSlot <= 0)
		{
			return "Co-op: joining the host...";
		}
		return "Co-op: player" @ (class'CoopRole'.default.AssignedSlot + 1) $ ", connected to the host"
			$ (class'CoopStatusLine'.static.Arriving() ? ". Loading the campaign." : "");
	}
	if (IsHosting())
	{
		foreach class'CoopRole'.default.ConnectedSlots(Slot)
		{
			S $= (S == "" ? "" : ", ") $ (Slot + 1);
		}
		return "Co-op: hosting on port" @ class'CoopLink'.default.HostPort $ (S == "" ? " - waiting for players" : " - players " $ S);
	}
	if (class'CoopLink'.default.bReopenPending || class'CoopLink'.default.bReopenAfterReturn)
	{
		return "Co-op: the other players rejoin after loading";
	}
	return "";
}
