//---------------------------------------------------------------------------------------
//  FILE:    CoopPlayersPanel.uc
//  PURPOSE: The co-op tag and the panel it opens (main menu, Avenger, Geoscape), on CoopHUDScreen. The tag is one
//           button at the top right, as wide as its text: "Co-op (2) · Control: Ann", and "Co-op (1) · Waiting for
//           players" on a host before any guest. The panel under it is closed until the player opens it (the tag, the
//           key C, the pad's Back button; CoopHeadquartersInput). It lists every player (their tag, name and colour,
//           their connection state or what they are doing: CoopRoster, CoopActivity) and the actions that apply now:
//           ask for or take control, follow the player with control, chat, the host address. A player is a row of the
//           game's own list item (UIMechaListItem) with the state or activity at its right (empty while the player does
//           nothing out of the ordinary); an action is one row named for it ("CHAT", CoopActionRow).
//           Both show over the screens the co-op parts show over (CoopHUDScreen.PanelScreen) and hide over every other
//           screen, the loading overlay, and while this player follows another one. The panel slides in and out
//           (CoopMotion), so it sits in an unanchored clip of this anchored holder.
//---------------------------------------------------------------------------------------
class CoopPlayersPanel extends UIPanel;

const PANEL_W = 500;
const TAG_H = 26;
const TAG_GAP = 6;             // between the tag and the panel
const MENU_Y = 214;            // the tag's top off the Avenger rooms (Geoscape, main menu)
const PAD = 14;
const LIST_Y = 58;
const BOTTOM_PAD = 12;
const ROW_H = 38;              // UIMechaListItem's height

struct CoopRow
{
	var string Desc;           // the row's text, Flash HTML
	var string Value;          // a player row's right-hand text
	var name Action;           // '' for a player row; else what its row does: ask, follow, chat, host
	var bool bDisabled;
};

var UIButton Tag;
var UIPanel Drawer;
var UIBGBox BG;
var UIX2PanelHeader Header;
var UIList List;
var array<CoopRow> Model;      // the rows now
var string Built;              // the rows the list holds
var string TagShown, PlainShown, ControlShown, PanelState;
var bool bOpen, bHasRows;
var int PlayerCount, Selected;

simulated function CoopPlayersPanel InitPlayers()
{
	InitPanel('CoopHUDPanelHolder');
	AnchorTopRight();
	SetPosition(-PANEL_W - class'CoopBatonPanel'.const.EdgeGap, class'CoopBatonPanel'.const.PanelY);
	Drawer = Spawn(class'UIPanel', self).InitPanel('CoopHUDPanel');
	Drawer.SetY(TAG_H + TAG_GAP);
	BG = class'CoopPanelStyle'.static.Frame(Drawer, 'CoopHUDBox', 0, 0, PANEL_W, LIST_Y + BOTTOM_PAD);
	Header = class'CoopPanelStyle'.static.Header(Drawer, 'CoopHUDHeader', "CO-OP PLAYERS", "", PAD, 12, PANEL_W - 2 * PAD);
	List = Spawn(class'UIList', Drawer);
	List.bAnimateOnInit = false;
	List.InitList('CoopPlayersList', PAD, LIST_Y, PANEL_W - 2 * PAD, ROW_H);
	Tag = Spawn(class'UIButton', self);
	Tag.bAnimateOnInit = false;
	Tag.InitButton('CoopTag', "", OnTagClicked);
	Tag.OnSizeRealized = PlaceTag;
	Selected = -1;
	Drawer.Hide();
	Tag.Hide();
	return self;
}

// The tag's right end lines up with the panel's.
simulated function PlaceTag()
{
	Tag.SetX(PANEL_W - Tag.Width);
}

simulated function OnTagClicked(UIButton Button)
{
	SetOpen(!bOpen);
}

// Opens or closes the panel. Open, the first action row is selected.
simulated function SetOpen(bool bNewOpen)
{
	bOpen = bNewOpen;
	Selected = bOpen ? FirstAction(-1, 1) : -1;
	ShowPlayers();
	SelectRow();
}

// Where the panel belongs: the main menu and the Avenger. In a mission the turn banner says whose turn it is.
simulated function bool PanelWanted()
{
	return !class'CoopSession'.static.InTactical() && (class'CoopSession'.static.IsConnected() || class'CoopLink'.default.bReconnecting
		|| class'CoopMenu'.static.IsHosting() || class'CoopHostButton'.static.Hosting());
}

static function string StateColor(int PState)
{
	switch (PState)
	{
	case class'CoopRoster'.const.PS_CONNECTED:    return "53B45E";
	case class'CoopRoster'.const.PS_RECONNECTING: return "FDCE2B";
	case class'CoopRoster'.const.PS_LOADING:      return "9ACBCB";
	case class'CoopRoster'.const.PS_LEFT:         return "BF1E2E";
	}
	return "828282";
}

// Control changed hands (CoopBatonPanel.RefreshAll): every panel's rows and tag say who has control at once.
static function ControlChanged()
{
	local CoopPlayersPanel Panel;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopPlayersPanel', Panel)
	{
		Panel.ShowRows();
	}
}

// The tag's text: the players, then what matters most to this player: the reconnect, the wait of a host with no guest, the
// holder of control (on the Avenger and the Geoscape).
static function string TagTextOf(int Players, bool bReconnecting, bool bGuest, bool bAvenger, string Control)
{
	local string Right;

	if (bReconnecting)
	{
		Right = "Reconnecting";
	}
	else if (Players <= 1)
	{
		Right = bGuest ? "" : "Waiting for players";
	}
	else if (bAvenger)
	{
		Right = Control;
	}
	if (Right == "")
	{
		return "Co-op (" $ Players $ ")";
	}
	return "Co-op (" $ Players $ ") " $ Chr(183) $ " " $ Right;
}

simulated function string TagText()
{
	return TagTextOf(PlayerCount, class'CoopLink'.default.bReconnecting, class'CoopRole'.static.IsGuest(),
		XComHeadquartersGame(WorldInfo.Game) != none, class'CoopBatonPanel'.static.ControlText());
}

// The rows are built with if/else only: with nested string ternaries the local row came out without its state
// and the others without their activity (avengerfeed 2026-11-18, compiled by the SDK's UCC).
// The log lines come at every change of the rows, also while the panel is closed or hidden.
simulated function ShowRows()
{
	local CoopRow Row;
	local string Plain, StateText, Activity, NameText, ControlLine;
	local int Slot, Players, PState, MySlot, ControlSlot;

	if (XComHeadquartersGame(WorldInfo.Game) != none && class'CoopSession'.static.IsConnected())
	{
		// before the rows: a request lost while the tag is hidden still times out
		class'CoopSession'.static.CheckRequestTimeout();
		class'CoopChat'.static.Init();
		ControlLine = class'CoopBatonPanel'.static.ControlText();
		if (class'CoopBatonPanel'.static.AskShown())
		{
			ControlLine = ControlLine $ " [" $ class'CoopBatonPanel'.static.AskText() $ "]";
		}
		if (ControlLine != ControlShown)
		{
			ControlShown = ControlLine;
			`log("control box:" @ ControlLine,, 'CoopCampaign');
		}
	}
	Model.Length = 0;
	if (PanelWanted())
	{
		MySlot = class'CoopRoster'.static.MySlot();
		ControlSlot = XComHeadquartersGame(WorldInfo.Game) != none ? class'CoopActivity'.static.ControlSlot() : -1;
		for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
		{
			PState = class'CoopRoster'.static.StateOf(Slot);
			if (Slot == MySlot)
			{
				PState = class'CoopRoster'.const.PS_CONNECTED;
			}
			if (PState == class'CoopRoster'.const.PS_NONE)
			{
				continue;
			}
			StateText = class'CoopRoster'.static.StateText(PState);
			// what this guest sees of the host while the host builds a mission or the guest reconnects
			if (class'CoopRoster'.static.GuestSide() && Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST
				&& class'CoopLink'.default.bReconnecting)
			{
				PState = class'CoopRoster'.const.PS_RECONNECTING;
				if (class'CoopMissionLoading'.default.bActive)
				{
					StateText = class'CoopMissionLoading'.default.bReturn ? "loading the Avenger" : "building the mission";
				}
				else
				{
					StateText = "reconnecting";
				}
			}
			Activity = "";
			if (PState == class'CoopRoster'.const.PS_CONNECTED)
			{
				if (Slot == MySlot)
				{
					Activity = class'CoopActivity'.default.LocalShown;
				}
				else
				{
					Activity = class'CoopActivity'.static.TextOf(Slot);
				}
			}
			NameText = class'CoopRoster'.static.ShortName(Slot);
			if (Slot == MySlot)
			{
				NameText = NameText $ " (you)";
			}
			Row.Desc = "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'><b>" $ class'CoopUnitFlag'.static.OwnerLabel(Slot)
				$ "</b></font>  " $ NameText;
			Row.Value = ValueOf(Activity, PState, StateText);
			Row.Action = '';
			Row.bDisabled = false;
			Model.AddItem(Row);
			if (Plain != "")
			{
				Plain = Plain $ " | ";
			}
			Plain = Plain $ class'CoopUnitFlag'.static.OwnerLabel(Slot) $ " " $ NameText $ " " $ StateText;
			if (Slot == ControlSlot)
			{
				Plain = Plain $ " has control";
			}
			if (Activity != "")
			{
				Plain = Plain $ " - " $ Activity;
			}
			Players++;
		}
	}
	PlayerCount = Players;
	bHasRows = Players > 0;
	if (Plain != PlainShown)
	{
		PlainShown = Plain;
		if (Plain != "")
		{
			`log("co-op HUD rows:" @ Plain,, 'CoopHUD');
		}
	}
	if (bHasRows)
	{
		AddActions();
	}
	ShowPlayers();
}

// The action rows that apply now, after the players, each only when its action applies. A row's text is the action, in
// capitals as the game's own menus write theirs ("ASK FOR CONTROL", "FOLLOW ANN", "CHAT", "HOST ADDRESS").
simulated function AddActions()
{
	local CoopRow Row;
	local int Holder;

	Row.Value = "";
	if (XComHeadquartersGame(WorldInfo.Game) != none && class'CoopSession'.static.IsConnected() && PlayerCount > 1)
	{
		if (class'CoopBatonPanel'.static.AskShown())
		{
			Row.Desc = ActionText(class'CoopBatonPanel'.static.AskText());
			Row.Action = 'ask';
			Row.bDisabled = class'CoopSession'.default.bRequestSent;
			Model.AddItem(Row);
		}
		if (class'CoopBatonPanel'.static.FollowShown(Movie.Pres.ScreenStack))
		{
			Holder = class'CoopFollow'.static.FollowableSlot();
			Row.Desc = ActionText("Follow" @ class'CoopRoster'.static.ShortName(Holder));
			Row.Action = 'follow';
			Row.bDisabled = false;
			Model.AddItem(Row);
		}
	}
	if (class'CoopSession'.static.IsConnected() && PlayerCount > 1)
	{
		Row.Desc = ActionText(class'CoopBatonPanel'.default.m_strChat);
		Row.Action = 'chat';
		Row.bDisabled = false;
		Model.AddItem(Row);
	}
	if (XComHeadquartersGame(WorldInfo.Game) != none && class'CoopRole'.static.IsHost() && class'CoopHostButton'.static.Hosting())
	{
		Row.Desc = ActionText("Host address");
		Row.Action = 'host';
		Row.bDisabled = false;
		Model.AddItem(Row);
	}
}

// An action row's text: capitals, as Flash HTML.
static function string ActionText(string Text)
{
	return class'CoopChat'.static.Escape(Caps(Text));
}

// A player row's right-hand text: what the player does when that is not the ordinary (an idle player, looking around
// the Avenger, has none), else the connection state in its colour when it is not "connected".
static function string ValueOf(string Activity, int PState, string StateText)
{
	if (Activity != "" && Activity != class'CoopActivity'.const.IDLE_TEXT)
	{
		return "<font color='#BFBFBF'>" $ class'CoopChat'.static.Escape(Activity) $ "</font>";
	}
	if (PState != class'CoopRoster'.const.PS_CONNECTED)
	{
		return "<font color='#" $ StateColor(PState) $ "'>" $ StateText $ "</font>";
	}
	return "";
}

// The model as one string, to tell whether the list needs to be built again.
simulated function string Signature()
{
	local string S;
	local int i;

	for (i = 0; i < Model.Length; i++)
	{
		S $= Model[i].Desc $ "|" $ Model[i].Value $ "|" $ Model[i].Action $ "|" $ Model[i].bDisabled $ ";";
	}
	return S;
}

// The list's rows, from the model: a player row is a value row, an action row an action row (CoopActionRow). A row's text
// is set once its Flash clip exists (the list item's init delegate).
simulated function BuildList()
{
	local UIMechaListItem Item;
	local CoopActionRow ActionRow;
	local int i;

	List.ClearItems();
	for (i = 0; i < Model.Length; i++)
	{
		if (Model[i].Action == '')
		{
			Item = UIMechaListItem(List.CreateItem(class'UIMechaListItem'));
		}
		else
		{
			ActionRow = CoopActionRow(List.CreateItem(class'CoopActionRow'));
			ActionRow.OnAction = RunAction;
			ActionRow.Action = Model[i].Action;
			Item = ActionRow;
		}
		Item.bAnimateOnInit = false;
		Item.metadataInt = i;
		Item.AddOnInitDelegate(FillRow);
		Item.InitListItem('', PANEL_W - 2 * PAD, 260);
	}
	List.SetHeight(Model.Length * ROW_H);
	BG.SetHeight(LIST_Y + Model.Length * ROW_H + BOTTOM_PAD);
	Built = Signature();
	SelectRow();
}

simulated function FillRow(UIPanel Panel)
{
	local UIMechaListItem Item;
	local CoopRow Row;

	Item = UIMechaListItem(Panel);
	if (Item == none || Item.metadataInt >= Model.Length)
	{
		return;
	}
	Row = Model[Item.metadataInt];
	if (Row.Action == '')
	{
		Item.UpdateDataValue(Row.Desc, Row.Value);
	}
	else
	{
		Item.UpdateDataDescription(Row.Desc);
		Item.SetDisabled(Row.bDisabled);
	}
}

simulated function RunAction(name Action)
{
	switch (Action)
	{
	case 'ask':
		class'CoopSession'.static.RequestBaton();
		ShowRows();
		break;
	case 'follow':
		class'CoopFollow'.static.Start(class'CoopFollow'.static.FollowableSlot());
		break;
	case 'chat':
		SetOpen(false);
		class'CoopChat'.static.Open();
		break;
	case 'host':
		SetOpen(false);
		class'CoopMenu'.static.OpenHostScreen();
		break;
	}
}

// The next action row from row From in direction Dir (1 or -1); -1 when there is none. A key moves between actions, not
// over the players' rows.
simulated function int FirstAction(int From, int Dir)
{
	local int i;

	for (i = From + Dir; i >= 0 && i < Model.Length; i += Dir)
	{
		if (Model[i].Action != '')
		{
			return i;
		}
	}
	return -1;
}

simulated function SelectRow()
{
	if (bOpen && Selected >= 0 && Selected < List.GetItemCount())
	{
		List.SetSelectedIndex(Selected, true);
		`log("co-op panel: row" @ Selected @ Model[Selected].Action @ "selected",, 'CoopHUD');
	}
}

// The tag and the panel show over CoopHUDScreen.PanelScreen, and only while there are rows to list; the panel while the
// player has opened it. On the Avenger rooms the tag stands under the resource bar; on the Geoscape and the main menu
// lower. A player who follows another has neither. While the game's comm link shows a voice line's portrait (top right,
// over the panel's right end) an open panel slides out; it slides in again when the line ends, and the tag stays: it ends
// above the portrait.
simulated function ShowPlayers()
{
	local UIScreen Top, Blocker;
	local CoopHostButton HostButton;
	local string Now, Text;
	local bool bRoom, bShown;

	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	if (!bHasRows)
	{
		Now = "none";
	}
	else if (Top != none && XComHeadquartersGame(WorldInfo.Game) != none && class'CoopFollow'.static.IsFollowing())
	{
		Now = "hidden while following";
	}
	else if (Top != none)
	{
		Now = (bOpen && !CommLinkShows()) ? "open" : "closed";
	}
	else if (class'CoopMissionLoading'.default.bActive)
	{
		Now = "hidden while loading";
	}
	else
	{
		Blocker = class'CoopMissionLoading'.static.TopScreen(Movie.Pres.ScreenStack);
		Now = "hidden over" @ (Blocker == none ? "no screen" : string(Blocker.Class.Name));
	}
	bShown = Now == "open" || Now == "closed";
	if (!bShown)
	{
		bOpen = false;
		Selected = -1;
	}
	if (Top != none)
	{
		bRoom = Top.IsA('UIAvengerHUD') || Top.IsA('UIFacilityGrid');
		SetY(bRoom ? class'CoopBatonPanel'.const.PanelY : MENU_Y);
	}
	if (bShown)
	{
		Text = TagText();
		if (Text != TagShown)
		{
			TagShown = Text;
			Tag.SetText(Text);
		}
		Tag.SetSelected(Now == "open");
		if (Signature() != Built && List.bIsInited)
		{
			BuildList();
		}
		Tag.Show();
	}
	else
	{
		Tag.Hide();
	}
	if (Now == "open")
	{
		class'CoopMotion'.static.SlideIn(Drawer);
	}
	else if (Now == "closed" || Now == "none")
	{
		class'CoopMotion'.static.SlideOut(Drawer);
	}
	else
	{
		// a screen opens over it: both go at once, with the game's own Avenger HUD
		class'CoopMotion'.static.HideNow(Drawer);
	}
	if (Now != PanelState)
	{
		PanelState = Now;
		`log("player panel:" @ Now,, 'CoopHUD');
	}
	foreach AllActors(class'CoopHostButton', HostButton)
	{
		HostButton.Refresh();    // it stands under the widget: not for up to a second under it as the panel slides in
	}
}

// The game's comm link shows a voice line's portrait (UINarrativeCommLink).
simulated function bool CommLinkShows()
{
	local UINarrativeCommLink Link;

	foreach AllActors(class'UINarrativeCommLink', Link)
	{
		if (Link.bIsInited && Link.bIsVisible)
		{
			return true;
		}
	}
	return false;
}

// The UI y under the widget, -1 while the tag is hidden (CoopBatonPanel.BottomY).
static function int WidgetBottomY(Actor AnyActor)
{
	local CoopPlayersPanel Panel;

	foreach AnyActor.AllActors(class'CoopPlayersPanel', Panel)
	{
		if (Panel.PanelState == "open")
		{
			return int(Panel.Y) + int(Panel.Drawer.Y) + int(Panel.BG.Height);
		}
		if (Panel.PanelState == "closed")
		{
			return int(Panel.Y) + TAG_H;
		}
	}
	return -1;
}

// The key a command stands for while the tag shows, or '' (not ours): chat, toggle (the panel opens or closes), up, down,
// activate, close. H opens the chat; C and the pad's Back button toggle the panel, Back only over the Avenger rooms,
// since the Geoscape uses it. Up, Down, A, Enter, B and Escape work the panel only while it is open.
static function name KeyAction(int Cmd, bool bPanelOpen, bool bPadRoom)
{
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_KEY_H:
		return 'chat';
	case class'UIUtilities_Input'.const.FXS_KEY_C:
		return 'toggle';
	case class'UIUtilities_Input'.const.FXS_BUTTON_SELECT:
		return bPadRoom ? 'toggle' : '';
	}
	if (!bPanelOpen)
	{
		return '';
	}
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_DPAD_UP:
	case class'UIUtilities_Input'.const.FXS_ARROW_UP:
		return 'up';
	case class'UIUtilities_Input'.const.FXS_DPAD_DOWN:
	case class'UIUtilities_Input'.const.FXS_ARROW_DOWN:
		return 'down';
	case class'UIUtilities_Input'.const.FXS_BUTTON_A:
	case class'UIUtilities_Input'.const.FXS_KEY_ENTER:
		return 'activate';
	case class'UIUtilities_Input'.const.FXS_BUTTON_B:
	case class'UIUtilities_Input'.const.FXS_KEY_ESCAPE:
		return 'close';
	}
	return '';
}

// CoopHeadquartersInput: the key action of Cmd on this machine now. '' while no tag shows, over a screen of the game's
// own (a text field on it takes the letters), or while the chat's row takes keys. While this player follows another
// one the tag is hidden and the follow bar has no chat button: H alone opens the chat.
static function name KeyFor(int Cmd)
{
	local CoopPlayersPanel Panel;
	local UIScreen Top;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopPlayersPanel', Panel)
	{
		Top = class'CoopHUDScreen'.static.PanelScreen(Panel.Movie.Pres.ScreenStack);
		if (Top == none || class'CoopChat'.static.IsTyping())
		{
			return '';
		}
		if (Panel.PanelState == "hidden while following")
		{
			return Cmd == class'UIUtilities_Input'.const.FXS_KEY_H ? 'chat' : '';
		}
		if (!(Panel.PanelState == "open" || Panel.PanelState == "closed"))
		{
			return '';
		}
		return KeyAction(Cmd, Panel.PanelState == "open", Top.IsA('UIAvengerHUD') || Top.IsA('UIFacilityGrid'));
	}
	return '';
}

// A key action but chat (CoopHeadquartersInput opens the chat) happens.
static function DoKey(name Action)
{
	local CoopPlayersPanel Panel;
	local int Next;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopPlayersPanel', Panel)
	{
		`log("co-op key:" @ Action,, 'CoopHUD');
		switch (Action)
		{
		case 'toggle':
			Panel.SetOpen(!Panel.bOpen);
			break;
		case 'close':
			Panel.SetOpen(false);
			break;
		case 'chat':
			Panel.SetOpen(false);
			break;
		case 'up':
		case 'down':
			Next = Panel.FirstAction(Panel.Selected, Action == 'up' ? -1 : 1);
			if (Next >= 0)
			{
				Panel.Selected = Next;
				Panel.SelectRow();
			}
			break;
		case 'activate':
			if (Panel.Selected >= 0 && Panel.Selected < Panel.Model.Length)
			{
				Panel.RunAction(Panel.Model[Panel.Selected].Action);
			}
			break;
		}
		return;
	}
}

// The panel of the current HUD, for the test harness.
static function CoopPlayersPanel Find(Actor AnyActor)
{
	local CoopPlayersPanel Panel;

	foreach AnyActor.AllActors(class'CoopPlayersPanel', Panel)
	{
		return Panel;
	}
	return none;
}

// Whether a row has the action now (the row exists while the action applies; the panel may be closed).
simulated function bool HasAction(name Action)
{
	local int i;

	for (i = 0; i < Model.Length; i++)
	{
		if (Model[i].Action == Action)
		{
			return true;
		}
	}
	return false;
}

// The test harness: the click on the action's row, without the mouse. False while no row has the action.
static function bool Click(Actor AnyActor, name Action)
{
	local CoopPlayersPanel Panel;

	Panel = Find(AnyActor);
	if (Panel == none || !Panel.HasAction(Action))
	{
		return false;
	}
	Panel.RunAction(Action);
	return true;
}

// "@panel": whether the tag shows, the control text, whether the ask row shows (disabled once the request went out) and
// its label.
simulated function string HarnessLine()
{
	local string Line;

	Line = "panel visible=" $ ((PanelState == "open" || PanelState == "closed") ? "true" : "false");
	Line = Line @ "label=\"" $ class'CoopBatonPanel'.static.ControlText() $ "\" button=" $ (HasAction('ask') ? "true" : "false");
	if (HasAction('ask') && class'CoopSession'.default.bRequestSent)
	{
		Line = Line $ ",disabled";
	}
	return Line @ "\"" $ class'CoopBatonPanel'.static.AskText() $ "\"";
}
