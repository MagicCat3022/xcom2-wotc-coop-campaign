//---------------------------------------------------------------------------------------
//  FILE:    CoopMenu.uc
//  PURPOSE: What the co-op buttons do (UIScreenListener_CoopMenu) and the status line.
//           Host (Avenger HUD "Host co-op"): give the campaign its co-op object if it has none
//             (two players, default squad split), then open the server: over Steam sockets with
//             an invite overlay when bSteamInvites (CoopSteamJoin), else on CoopLink.DefaultPort
//             for direct IP, and a dialog with the address friends join at (ShowHostAddress).
//             Guests that join get the campaign and enter the Avenger by themselves.
//           Join (main menu "JOIN CO-OP"): the hosts this player joined before (CoopJoinScreen), or, with none,
//             a text dialog for the host's address ("1.2.3.4" or "1.2.3.4:7778"); then CoopLink.GuestConnect. Text
//             that is no such address opens a dialog with an example, then the text dialog again with that text.
//---------------------------------------------------------------------------------------
class CoopMenu extends Object dependson(CoopGuestMemory);

var string Address;    // the host dialog's "Copy address"
var string Typed;      // the address dialog's text that was no address, for the dialog when it opens again

static function bool IsHosting()
{
	return `XCOMNETMANAGER.HasServerConnection();
}

static function HostFromAvenger()
{
	local XComGameState NewGameState;
	local XComGameState_CoopCampaign Coop;

	if (class'CoopRole'.static.IsGuest() || IsHosting())
	{
		return;
	}
	if (!class'CoopRole'.static.CoopActive())
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: start hosting");
		Coop = class'XComGameState_CoopCampaign'.static.GetForChange(NewGameState);
		Coop.SetDefaultSquadSplit(class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission());
		`GAMERULES.SubmitGameState(NewGameState);
		`log("host: this campaign is now a co-op campaign:" @ Coop.Describe(),, 'CoopMenu');
	}
	class'CoopSaveTags'.static.NoteThisCampaign();
	if (class'CoopSteamJoin'.default.bSteamInvites)
	{
		`log("host: hosting over Steam (invites)",, 'CoopMenu');
		class'CoopSteamJoin'.static.HostSteam();
	}
	else
	{
		`log("host: hosting for direct IP on port" @ class'CoopLink'.default.DefaultPort,, 'CoopMenu');
		class'CoopLink'.static.HostOpen(class'CoopLink'.default.DefaultPort);
	}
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
		Data.strText = "That is not an IP address. Example: 192.168.1.20:7778";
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

// After "Host co-op": the address friends join at. The game reads one address of this PC (LocalAddress), not its
// public one (that needs a web request).
static function ShowHostAddress()
{
	local TDialogueBoxData Data;
	local CoopMenu Menu;
	local string Here, Kind, Port, OnNetwork, OnTailscale;

	if (`PRESBASE == none || class'CoopLink'.default.bHostSteam || !IsHosting())
	{
		return;
	}
	Here = LocalAddress();
	Kind = AddressKind(Here);
	Port = string(class'CoopLink'.default.HostPort);
	Menu = new class'CoopMenu';
	OnNetwork = "this PC's IPv4 address and port " $ Port;
	OnTailscale = "this PC's 100.x address and port " $ Port;
	if (Here != "")
	{
		Menu.Address = Here $ ":" $ Port;
		Data.strAccept = "Copy address";
		if (Kind == "tailscale")
		{
			OnTailscale = Menu.Address;
		}
		else if (Kind == "maybe virtual")
		{
			OnNetwork = Menu.Address $ ". It can belong to a virtual adapter (WSL, Hyper-V, Docker).";
		}
		else
		{
			OnNetwork = Menu.Address;
		}
	}
	Data.eType = eDialog_Normal;
	Data.strTitle = "Hosting co-op";
	Data.strText = "Friends click Join co-op on the main menu and enter one of these addresses.\n\n"
		$ "Same network: " $ OnNetwork $ "\n"
		$ "Tailscale: " $ OnTailscale $ "\n"
		$ "Internet: your public IP (search 'what is my IP') and port " $ Port $ ". Your router must forward UDP port "
		$ Port $ " to this PC.\n\n"
		$ "If friends on your network cannot connect, run ipconfig and use the IPv4 address of your Wi-Fi or Ethernet "
		$ "adapter. The mod's README shows how to set up the port forward and Tailscale.";
	Data.strCancel = "Close";
	Data.fnCallback = Menu.OnHostDialog;
	`PRESBASE.UIRaiseDialog(Data);
	`log("host dialog: address" @ (Here != "" ? Here : "unknown") @ "(" $ Kind $ ") port" @ Port,, 'CoopMenu');
}

function OnHostDialog(Name eAction)
{
	if (eAction == 'eUIAction_Accept' && Address != "")
	{
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().CopyToClipboard(Address);
		`log("host dialog: copied" @ Address,, 'CoopMenu');
	}
}

// This PC's IPv4 address as the engine picks it (UE3's local host address: the first address of the PC's name), ""
// when it has none but the loopback one.
static function string LocalAddress()
{
	local InternetLink Link;
	local InternetLink.IpAddr Addr;
	local string Text;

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

// What an IPv4 address likely is: "tailscale" (Tailscale gives each PC an address in 100.64.0.0/10), "maybe virtual"
// (WSL, Hyper-V and Docker give their adapters addresses in 172.16.0.0/12; a PC without a network address takes one
// in 169.254.0.0/16), else "network".
static function string AddressKind(string Address)
{
	local array<string> Octets;
	local int First, Second;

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
	if ((First == 172 && Second >= 16 && Second < 32) || (First == 169 && Second == 254))
	{
		return "maybe virtual";
	}
	return "network";
}

// One line for the status panel; "" hides it.
static function string StatusText()
{
	local int Slot;
	local string S;

	// before IsGuest: each reconnect attempt opens a client connection for a moment. No countdown here: the panel logs
	// each new text, and the loading overlay (CoopLoadingScreen) shows the time left.
	if (class'CoopLink'.default.bReconnecting)
	{
		if (class'CoopMissionLoading'.default.bHostLeft)
		{
			return "Co-op: the host left. Reconnecting...";
		}
		return "Co-op: the host is building a mission or loading. Reconnecting...";
	}
	if (class'CoopRole'.static.IsGuest())
	{
		if (class'CoopRole'.default.AssignedSlot <= 0)
		{
			return "Co-op: joining the host...";
		}
		S = class'CoopStatusLine'.static.Progress();
		return "Co-op: player" @ (class'CoopRole'.default.AssignedSlot + 1) $ ", connected to the host"
			$ (S == "" ? "" : ". Receiving the host's game: " $ S);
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
