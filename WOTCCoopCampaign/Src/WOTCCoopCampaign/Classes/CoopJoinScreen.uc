//---------------------------------------------------------------------------------------
//  FILE:    CoopJoinScreen.uc
//  PURPOSE: "JOIN CO-OP" on the main menu when this player joined hosts before, in the game's framed panel
//           (CoopPanelStyle): the recent hosts (CoopGuestMemory), newest first, a list of the game's two-column rows
//           (the host's name at the left, its address and the day of the last join at the right) that a click, Enter or
//           the pad's A joins, then "Enter an address" (the address dialog) and "Cancel" at the right.
//---------------------------------------------------------------------------------------
class CoopJoinScreen extends UIScreen dependson(CoopGuestMemory);

const BOX_X = 510;
const BOX_Y = 250;
const BOX_W = 900;
const ROW_X = 40;      // the rows' and buttons' inset from the box's sides
const LIST_Y = 110;    // the recent hosts' top, in the box
const CANCEL_W = 200;

var array<CoopGuestMemory.RecentHost> Shown;
var UIList HostList;
var bool bJoining;     // a host was picked: the click that follows (a mouse's second event) picks nothing

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local UIButton Button;
	local CoopListRow Row;
	local string Logged;
	local int i, RowY;

	super.InitScreen(InitController, InitMovie, InitName);
	Shown = class'CoopGuestMemory'.static.RecentHosts();
	RowY = BOX_Y + LIST_Y + class'CoopPanelStyle'.const.LIST_ROW_H * Shown.Length;

	Fill = Spawn(class'UIPanel', self).InitPanel('CoopJoinFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	class'CoopPanelStyle'.static.Frame(self, 'CoopJoinBox', BOX_X, BOX_Y, BOX_W, LIST_Y + class'CoopPanelStyle'.const.LIST_ROW_H * Shown.Length + 80);
	class'CoopPanelStyle'.static.Header(self, 'CoopJoinTitle', "JOIN CO-OP", "Click a host you joined before, or enter an address.",
		BOX_X + ROW_X, BOX_Y + 20, BOX_W - 2 * ROW_X);

	if (Shown.Length > 0)
	{
		HostList = class'CoopPanelStyle'.static.NewList(self, 'CoopRecentHosts', BOX_X + ROW_X, BOX_Y + LIST_Y, BOX_W - 2 * ROW_X, Shown.Length);
		HostList.OnItemClicked = OnListClicked;
	}
	for (i = 0; i < Shown.Length; i++)
	{
		Row = class'CoopPanelStyle'.static.NewRow(HostList, name("CoopRecentHost" $ i));
		Row.ShowValue(NameColumn(Shown[i]), AddressColumn(Shown[i]));
		Row.OnSelectorClickDelegate = OnRowClicked;
		Logged $= (i == 0 ? "" : " / ") $ HostLabel(Shown[i]);
	}
	if (HostList != none)
	{
		HostList.SetSelectedIndex(0, true);
	}
	Spawn(class'UIButton', self).InitButton('CoopJoinAddress', "Enter an address", OnAddressClicked).SetPosition(BOX_X + ROW_X, RowY + 10);
	Button = Spawn(class'UIButton', self);
	Button.SetResizeToText(false);
	Button.InitButton('CoopJoinCancel', "Cancel", OnCancelClicked);
	Button.SetWidth(CANCEL_W);
	Button.SetPosition(BOX_X + BOX_W - ROW_X - CANCEL_W, RowY + 10);
	`log("join screen: recent hosts" @ Shown.Length $ ":" @ Logged,, 'CoopMenu');
}

// "Ann - 192.168.1.20:7778 - last joined 2026-11-29": the log's line for a host, and the host's row said in one line.
static function string HostLabel(CoopGuestMemory.RecentHost Entry)
{
	return (Entry.HostName != "" ? Entry.HostName $ " - " : "") $ (Entry.bSteam ? "Steam" : Entry.Host $ ":" $ Entry.Port)
		$ " - last joined " $ Entry.JoinedOn;
}

// A row's left column: the host's name, else where it is. The colour is the row's own: a focused row inverts it.
static function string NameColumn(CoopGuestMemory.RecentHost Entry)
{
	return class'CoopPanelStyle'.static.Sized(class'CoopChat'.static.Escape(Entry.HostName != "" ? Entry.HostName : AddressOf(Entry)), 20);
}

// A row's right column: its address and, smaller, the day of the last join.
static function string AddressColumn(CoopGuestMemory.RecentHost Entry)
{
	return class'CoopPanelStyle'.static.Sized(AddressOf(Entry), 20)
		$ class'CoopPanelStyle'.static.Sized("   last joined " $ Entry.JoinedOn, 16);
}

static function string AddressOf(CoopGuestMemory.RecentHost Entry)
{
	return Entry.bSteam ? "Steam" : Entry.Host $ ":" $ Entry.Port;
}

// A click on a row of the list.
simulated function OnListClicked(UIList ContainerList, int ItemIndex)
{
	JoinHost(ItemIndex);
}

// Enter or the pad's A on the selected row.
simulated function OnRowClicked(UIMechaListItem Row)
{
	JoinHost(HostList.GetItemIndex(Row));
}

simulated function JoinHost(int i)
{
	if (bJoining || i < 0 || i >= Shown.Length)
	{
		return;
	}
	bJoining = true;
	CloseScreen();
	`log("join: recent host" @ i @ HostLabel(Shown[i]),, 'CoopMenu');
	class'CoopLink'.static.GuestConnect(Shown[i].Host, Shown[i].Port, Shown[i].bSteam);
}

simulated function OnAddressClicked(UIButton Button)
{
	CloseScreen();
	class'CoopMenu'.static.OpenAddressDialog();
}

simulated function OnCancelClicked(UIButton Button)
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
	// the list takes the arrows, Enter and A, as the game's own list screens forward them to their list
	if (HostList != none && CheckInputIsReleaseOrDirectionRepeat(cmd, arg) && HostList.OnUnrealCommand(cmd, arg))
	{
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
	// the main menu a guest comes back to plays the shell's intro cinematic, which hides screens without this
	bShowDuringCinematic = true;
}
