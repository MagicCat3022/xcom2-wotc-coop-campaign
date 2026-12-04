//---------------------------------------------------------------------------------------
//  FILE:    CoopJoinScreen.uc
//  PURPOSE: "JOIN CO-OP" on the main menu when this player joined hosts before, in the game's framed panel
//           (CoopPanelStyle): the recent hosts (CoopGuestMemory), newest first, a list of the game's two-column rows
//           (the host's name and, in grey, how long ago the last join was at the left, its address at the right) that a
//           click, Enter or the pad's A joins, then "Enter an address" (the address dialog) and "Cancel" at the right.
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
var array<CoopListRow> HostRows;
var string Today;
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
	Today = TodayText();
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
		HostList.OnSelectionChanged = OnSelectionChanged;
	}
	for (i = 0; i < Shown.Length; i++)
	{
		Row = class'CoopPanelStyle'.static.NewRow(HostList, name("CoopRecentHost" $ i));
		Row.ShowValue(NameColumn(Shown[i], Today, i == 0), AddressColumn(Shown[i]));
		HostRows.AddItem(Row);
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

// "Ann - 192.168.1.20:7778 - last joined 2026-11-29": the log's line for a host.
static function string HostLabel(CoopGuestMemory.RecentHost Entry)
{
	return (Entry.HostName != "" ? Entry.HostName $ " - " : "") $ (Entry.bSteam ? "Steam" : Entry.Host $ ":" $ Entry.Port)
		$ " - last joined " $ Entry.JoinedOn;
}

// A row's left column: the host's name, else where it is, then in grey the age of the last join. The game's row inverts
// its own text on the selected row (dark on cyan), but not a colour set in HTML: the selected row's texts have their
// colours here, a dark one for the age that reads on the cyan, and a grey one on the dark panel.
static function string NameColumn(CoopGuestMemory.RecentHost Entry, string Today, bool bSelected)
{
	local string Age;

	Age = AgeText(Entry.JoinedOn, Today);
	return class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Entry.HostName != "" ? Entry.HostName : AddressOf(Entry)), 20,
			bSelected ? "000101" : "9ACBCB")
		$ (Age == "" ? "" : class'CoopPanelStyle'.static.Styled("    " $ Age, 16, bSelected ? "2E3E3E" : class'CoopPanelStyle'.const.NOTE_COLOUR));
}

// The selection moved: each row's name column takes the colours of its state.
simulated function OnSelectionChanged(UIList ContainerList, int ItemIndex)
{
	local int i;

	for (i = 0; i < HostRows.Length; i++)
	{
		HostRows[i].Desc.SetHTMLText(NameColumn(Shown[i], Today, i == ItemIndex));
	}
}

// A row's right column: its address.
static function string AddressColumn(CoopGuestMemory.RecentHost Entry)
{
	return class'CoopPanelStyle'.static.Sized(AddressOf(Entry), 20);
}

static function string AddressOf(CoopGuestMemory.RecentHost Entry)
{
	return Entry.bSteam ? "Steam" : Entry.Host $ ":" $ Entry.Port;
}

// Today as CoopGuestMemory.JoinedToday writes a day: "2026-11-29".
static function string TodayText()
{
	local int Y, Mo, DoW, D, H, Mi, S, Ms;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Y, Mo, DoW, D, H, Mi, S, Ms);
	return Y $ "-" $ (Mo < 10 ? "0" : "") $ Mo $ "-" $ (D < 10 ? "0" : "") $ D;
}

// The day a "2026-11-29" falls on, counted from a fixed day (the days of the civil calendar); -1 for another text.
static function int DayNumber(string Day)
{
	local array<string> Parts;
	local int Y, Mo, D, Era, YearOfEra, DayOfYear;

	Parts = SplitString(Day, "-", true);
	if (Parts.Length != 3)
	{
		return -1;
	}
	Y = int(Parts[0]);
	Mo = int(Parts[1]);
	D = int(Parts[2]);
	if (Y < 1 || Mo < 1 || Mo > 12 || D < 1 || D > 31)
	{
		return -1;
	}
	if (Mo <= 2)
	{
		Y--;
	}
	Era = Y / 400;
	YearOfEra = Y - Era * 400;
	DayOfYear = (153 * (Mo + (Mo > 2 ? -3 : 9)) + 2) / 5 + D - 1;
	return Era * 146097 + YearOfEra * 365 + YearOfEra / 4 - YearOfEra / 100 + DayOfYear;
}

// How long before Today (both "2026-11-29") a join was: "today", "yesterday", "3 days ago", "2 weeks ago", "5 months ago",
// "2 years ago"; "" when a day is no date, or lies after Today.
static function string AgeText(string JoinedOn, string Today)
{
	local int Days, Count;
	local string Unit;

	Days = DayNumber(Today) - DayNumber(JoinedOn);
	if (DayNumber(Today) < 0 || DayNumber(JoinedOn) < 0 || Days < 0)
	{
		return "";
	}
	if (Days == 0)
	{
		return "today";
	}
	if (Days == 1)
	{
		return "yesterday";
	}
	if (Days < 7)
	{
		Count = Days;
		Unit = "day";
	}
	else if (Days < 30)
	{
		Count = Days / 7;
		Unit = "week";
	}
	else if (Days < 365)
	{
		Count = Days / 30;
		Unit = "month";
	}
	else
	{
		Count = Days / 365;
		Unit = "year";
	}
	return string(Count) @ Unit $ (Count == 1 ? "" : "s") @ "ago";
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
