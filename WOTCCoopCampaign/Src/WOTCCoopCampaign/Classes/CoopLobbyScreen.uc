//---------------------------------------------------------------------------------------
//  FILE:    CoopLobbyScreen.uc
//  PURPOSE: The co-op screen: the pause menu's "Co-op" item opens it, in missions and on the Avenger, for the host
//           and the guests (UIScreenListener_CoopPauseMenu adds the item while Offered). In the game's framed panel
//           (CoopPanelStyle), as the hosting dialog: the title CO-OP over a line that says whose campaign this is, then
//           the lobby, one row per player of the game's two-column row (CoopListRow): their tag (HOST, P2...) and name
//           at the left; at the right their state and, in grey, the soldiers they move. Under the lobby the actions
//           that apply now, one row each (CoopActionRow), a muted line that says why an action is off, and Close.
//           The rows read the sources the co-op panel and the drop waits read; this screen keeps no state of its own:
//             state: CoopRoster (connected, loading, reconnecting, left), CoopDropWait.WaitOf (a guest the mission
//               waits for, with the time it has been away: "dropped 2:31 ago", "loading, 1:32 so far"),
//               CoopDropWait.GuestPlays (the host plays for a guest: "away"), the turn banner's player in a mission
//               (playing or watching), CoopActivity on the Avenger ("in the Armory"), and the host's own row: hosting
//               or not;
//             soldiers: the squad (XComHQ.Squad) by owner on the Avenger (CoopOwnership), by the player who gives
//               them orders in a mission (CoopRole.ControllerOf), the living ones still on the map.
//           Actions, the host's only (a guest's lobby is read-only): HOST CO-OP while no server is up or on its way
//           (the screen and the pause menu close, then CoopMenu.HostAndShow: direct IP and the hosting dialog), the
//           Steam row (CoopMenu.SteamFromAvenger, labelled for CoopMenu.SteamButtonState: invite, switch to Steam, or
//           off with the hosting dialog's reason), while hosting ADDRESS AND MISSION TURNS (the hosting dialog,
//           over this screen), in a mission ASSIGN SOLDIERS (CoopAssignScreen: the host picks who plays a soldier from
//           the next XCOM turn; off while no other player is connected), and the wait box's buttons TAKE OVER NOW and
//           START WITHOUT BOB while a guest's wait runs (CoopDropWait: no time limit ends one, and the box's buttons
//           take only the mouse; here the keyboard and a controller reach them too). A later co-op action is one more
//           entry in Actions (BuildActions) and one more case in RunAction; a per-player fact is one more part of a
//           player row (PlayerRow).
//           The screen follows the game each half second, also while the pause menu pauses the world (bAlwaysTick).
//           It builds its lists again only when a row or an action comes, goes or changes its label (Signature); a
//           row whose state alone changed, as a time away does each second, gets its new text in place (ShowValues).
//           Rebuilt each second, the lists blinked while a guest was away and a click on TAKE OVER NOW could land on
//           a row that was gone (run 20261207-051749-test_dropwait_restart: the shot found no action row).
//---------------------------------------------------------------------------------------
class CoopLobbyScreen extends UIScreen;

const BOX_W = 900;
const PAD = 40;              // the box's inset to the header, rows and buttons
const HEADER_Y = 20;
const LIST_Y = 100;          // the lobby's top, in the box
const ACTIONS_GAP = 16;      // between the lobby and the actions
const WHY_H = 34;            // what the line under the actions adds
const BUTTON_GAP = 16;
const BUTTON_H = 36;
const BOTTOM_PAD = 24;
const CLOSE_W = 200;
const MAX_ACTIONS = 6;
const MAX_SOLDIER_NAMES = 3; // more soldiers read "+N"
const REFRESH_SECONDS = 0.5;
const NORMAL_COLOUR = "BFBFBF";

struct CoopLobbyRow
{
	var int Slot;
	var string Desc;          // the left column, Flash HTML: tag and name
	var string Value;         // the right column, Flash HTML: state and soldiers
	var string Plain;         // the row for the log: "HOST Ann (you): hosting - Kim, Ito"
};

struct CoopLobbyAction
{
	var name Action;          // what RunAction does: host, steam, dialog, takeover, startwithout
	var string Label;
	var bool bDisabled;
	var string Why;           // why it is off, under the actions
};

var array<CoopLobbyRow> Rows;
var array<CoopLobbyAction> Actions;
var string Built;             // Signature of the lists on screen
var string BuiltValues;       // Values of the player rows on screen
var string LoggedRows, LoggedActions;
var string ShownLabel;        // the line under the title, as sent to the header
var UIBGBox BoxFrame;
var UIX2PanelHeader Header;
var UIList PlayerList, ActionList;
var UIText Why;
var UIButton CloseButton;
var int BoxX, BoxY;

// ---------------------------------------------------------------- opening

// The pause menu offers the screen: to a guest of a co-op campaign; to the host on the Avenger, where it can host; in
// a mission, once the campaign is a co-op one (a mission built as a single-player one becomes co-op only at its first
// unit actions: CoopLink.HostFirstMission).
static function bool Offered()
{
	if (class'CoopRole'.static.IsGuest() || class'CoopRoster'.static.GuestSide()
		|| class'CoopSession'.static.InTactical())
	{
		return class'CoopRole'.static.CoopActive();
	}
	return XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) != none;
}

// The screen, unless it is open.
static function Open()
{
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack.IsInStack(class'CoopLobbyScreen'))
	{
		return;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopLobbyScreen', Pres));
}

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local string View;

	super.InitScreen(InitController, InitMovie, InitName);
	Fill = Spawn(class'UIPanel', self).InitPanel('CoopLobbyFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	BoxX = (class'UIMovie'.default.UI_RES_X - BOX_W) / 2;
	BoxFrame = class'CoopPanelStyle'.static.Frame(self, 'CoopLobbyBox', BoxX, 0, BOX_W, LIST_Y);
	Header = class'CoopPanelStyle'.static.Header(self, 'CoopLobbyTitle', "CO-OP", HeaderLabel(), BoxX + PAD, HEADER_Y,
		BOX_W - 2 * PAD);
	ShownLabel = HeaderLabel();
	PlayerList = class'CoopPanelStyle'.static.NewList(self, 'CoopLobbyPlayers', BoxX + PAD, LIST_Y, BOX_W - 2 * PAD,
		class'CoopRoster'.const.MAX_PLAYERS);
	ActionList = class'CoopPanelStyle'.static.NewList(self, 'CoopLobbyActions', BoxX + PAD, LIST_Y, BOX_W - 2 * PAD,
		MAX_ACTIONS);
	// the rows go in once both lists' clips exist, then follow the timer
	PlayerList.AddOnInitDelegate(ListInited);
	ActionList.AddOnInitDelegate(ListInited);
	Why = Spawn(class'UIText', self).InitText('CoopLobbyWhy');
	Why.SetWidth(BOX_W - 2 * PAD);
	CloseButton = Spawn(class'UIButton', self);
	CloseButton.SetResizeToText(false);
	CloseButton.InitButton('CoopLobbyClose', "Close", OnCloseClicked);
	CloseButton.SetWidth(CLOSE_W);
	View = class'CoopRoster'.static.GuestSide() ? "guest view" : "host view";
	`log("co-op screen: opened," @ View,, 'CoopMenu');
	Refresh();
	SetTimer(REFRESH_SECONDS, true, nameof(Refresh));
}

simulated function ListInited(UIPanel Panel)
{
	Refresh();
}

// The line under the title: whose campaign this is.
static function string HeaderLabel()
{
	if (class'CoopRoster'.static.GuestSide())
	{
		return "You play in " $ class'CoopRoster'.static.ShortName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			$ "'s campaign.";
	}
	return class'CoopMenu'.static.ServerOpenOrPending() ? "You host this campaign." : "Host to let friends join this campaign.";
}

// ---------------------------------------------------------------- the rows

simulated function Refresh()
{
	local string Text;
	local int i;

	Text = HeaderLabel();
	if (Text != ShownLabel && Header.bIsInited)
	{
		ShownLabel = Text;
		class'CoopPanelStyle'.static.SetHeaderText(Header, "CO-OP", Text);
	}
	Text = "";

	BuildRows();
	BuildActions();
	if (PlayerList.bIsInited && ActionList.bIsInited)
	{
		if (Signature() != Built)
		{
			BuildLists();
		}
		else if (Values() != BuiltValues)
		{
			ShowValues();
		}
	}
	for (i = 0; i < Rows.Length; i++)
	{
		Text $= (i == 0 ? "" : " | ") $ Rows[i].Plain;
	}
	// every row again, one line each, when one of them changed
	if (Text != LoggedRows)
	{
		LoggedRows = Text;
		for (i = 0; i < Rows.Length; i++)
		{
			`log("co-op screen row:" @ Rows[i].Plain,, 'CoopMenu');
		}
	}
	Text = "";
	for (i = 0; i < Actions.Length; i++)
	{
		// a name prints as the name table first spelled it ('Dialog', 'STEAM'): lower case keeps the log the same
		Text $= (i == 0 ? "" : ", ") $ Locs(string(Actions[i].Action)) $ (Actions[i].bDisabled ? " (off)" : "");
	}
	if (Text == "")
	{
		Text = "none";
	}
	if (Text != LoggedActions)
	{
		LoggedActions = Text;
		`log("co-op screen actions:" @ Text,, 'CoopMenu');
	}
}

// One row per player the roster knows, in slot order; this player's own row always.
simulated function BuildRows()
{
	local int Slot, MySlot;

	Rows.Length = 0;
	MySlot = class'CoopRoster'.static.MySlot();
	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		if (Slot == MySlot || class'CoopRoster'.static.StateOf(Slot) != class'CoopRoster'.const.PS_NONE)
		{
			Rows.AddItem(PlayerRow(Slot, Slot == MySlot));
		}
	}
}

simulated function CoopLobbyRow PlayerRow(int Slot, bool bMe)
{
	local CoopLobbyRow Row;
	local string Who, Line, Colour, Soldiers;
	local int WaitPhase, Gone;
	local bool bMission, bGuestSide, bAway, bPlaying;

	bMission = class'CoopSession'.static.InTactical();
	bGuestSide = class'CoopRoster'.static.GuestSide();
	if (!class'CoopDropWait'.static.WaitOf(Slot, WaitPhase, Gone))
	{
		WaitPhase = 0;
	}
	// the host plays for a guest it does not wait for: only the host knows (CoopDropWait.GuestPlays)
	bAway = bMission && !bGuestSide && Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST
		&& class'CoopLink'.default.bMissionRunning && !class'CoopDropWait'.static.GuestPlays(Slot);
	bPlaying = bMission && class'CoopTurnBanner'.default.ShownSlot >= 0
		&& class'CoopTurnBanner'.default.ShownMap == WorldInfo.GetMapName()
		&& (class'CoopTactical'.static.SharedTurns() || class'CoopTurnBanner'.default.ShownSlot == Slot);
	Line = StateText(class'CoopRoster'.static.StateOf(Slot), bMe, Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST,
		class'CoopMenu'.static.ServerOpenOrPending(), WaitPhase, bAway, bMission, bPlaying,
		bMe ? class'CoopActivity'.default.LocalShown : class'CoopActivity'.static.TextOf(Slot), Colour);
	Soldiers = SoldiersOf(Slot, bMission);
	Who = RowName(Slot, bMe) $ (bMe ? " (you)" : "");
	Row.Slot = Slot;
	// the name in the player's colour; the slot's tag (HOST, P2) stays in the log line only
	Row.Desc = "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'><b>" $ class'CoopChat'.static.Escape(Who) $ "</b></font>";
	Row.Value = class'CoopPanelStyle'.static.Styled(Line, 20, Colour)
		$ (Soldiers == "" ? "" : class'CoopPanelStyle'.static.Styled("    " $ class'CoopChat'.static.Escape(Soldiers), 18,
			class'CoopPanelStyle'.const.NOTE_COLOUR));
	Row.Plain = class'CoopUnitFlag'.static.OwnerLabel(Slot) @ Who $ ":" @ Line $ (Soldiers == "" ? "" : " - " $ Soldiers);
	return Row;
}

// A player's name for a row: the roster's; for this player before the roster knows a name (the host before it hosts),
// the game's own name, cut as CoopRoster.ShortName cuts; else the slot ("Host", "Player 2").
static function string RowName(int Slot, bool bMe)
{
	local string Own;

	Own = class'CoopRoster'.static.LocalName();
	if (!bMe || Own == "" || (Slot < class'CoopRoster'.default.PlayerNames.Length && class'CoopRoster'.default.PlayerNames[Slot] != ""))
	{
		return class'CoopRoster'.static.ShortName(Slot);
	}
	return Len(Own) > class'CoopRoster'.const.MAX_NAME_CHARS ? Left(Own, class'CoopRoster'.const.MAX_NAME_CHARS - 3) $ "..." : Own;
}

// What a player's row says of them, the first that holds, and its colour (Colour, hex):
//   this player's own row: the host's "hosting" or "not hosting", a guest's "connected";
//   a wait of the mission for that guest (WaitPhase, CoopDropWait.PHASE_*): "rejoining" while its connection is closed,
//     else "loading" (no clock: the game shows none while it waits);
//   the roster's left, rejoining, loading;
//   bAway: the host plays for that guest: "away, you play for them";
//   in a mission (bMission): "playing" in that player's turn (bPlaying), else "watching";
//   on the Avenger what that player does (CoopActivity: "in the Armory"), nothing out of the ordinary: "connected".
static function string StateText(int PState, bool bMe, bool bHostRow, bool bHosting, int WaitPhase,
	bool bAway, bool bMission, bool bPlaying, string Activity, out string Colour)
{
	Colour = NORMAL_COLOUR;
	if (bMe)
	{
		if (bHostRow)
		{
			return bHosting ? "hosting" : "not hosting";
		}
		return "connected";
	}
	if (WaitPhase == class'CoopDropWait'.const.PHASE_RECONNECTING)
	{
		Colour = class'CoopPlayersPanel'.static.StateColor(class'CoopRoster'.const.PS_RECONNECTING);
		return "rejoining";
	}
	if (WaitPhase != 0)
	{
		Colour = class'CoopPlayersPanel'.static.StateColor(class'CoopRoster'.const.PS_LOADING);
		return "loading";
	}
	if (PState == class'CoopRoster'.const.PS_LEFT)
	{
		Colour = class'CoopPlayersPanel'.static.StateColor(class'CoopRoster'.const.PS_NONE);
		return "left";
	}
	if (PState == class'CoopRoster'.const.PS_RECONNECTING || PState == class'CoopRoster'.const.PS_LOADING)
	{
		Colour = class'CoopPlayersPanel'.static.StateColor(PState);
		return class'CoopRoster'.static.StateText(PState);
	}
	if (bAway)
	{
		Colour = class'CoopPlayersPanel'.static.StateColor(class'CoopRoster'.const.PS_RECONNECTING);
		return "away, you play for them";
	}
	if (bMission)
	{
		return bPlaying ? "playing" : "watching";
	}
	if (Activity != "" && Activity != class'CoopActivity'.const.IDLE_TEXT)
	{
		return Locs(Left(Activity, 1)) $ Mid(Activity, 1);
	}
	return "connected";
}

// The soldiers of the player in Slot: on the Avenger the squad's soldiers that player owns; in a mission the squad's
// living soldiers still on the map that player gives orders to (CoopRole.ControllerOf: the host's while it plays for an
// away guest, and every soldier nobody owns).
static function string SoldiersOf(int Slot, bool bMission)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<string> Names;
	local int Mover;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		return "";
	}
	foreach XComHQ.Squad(Ref)
	{
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit == none || (bMission && (!Unit.IsAlive() || Unit.bRemovedFromPlay)))
		{
			continue;
		}
		Mover = class'CoopOwnership'.static.OwnerOf(Unit);
		if (bMission)
		{
			Mover = class'CoopRole'.static.ControllerOf(Mover);
		}
		if (Mover == Slot)
		{
			Names.AddItem(Unit.GetLastName());
		}
	}
	return SoldierText(Names);
}

// "Kim, Ito, Zhang", and past MAX_SOLDIER_NAMES the count of the rest: "Kim, Ito, Zhang +2".
static function string SoldierText(array<string> Names)
{
	local string Text;
	local int i;

	for (i = 0; i < Names.Length && i < MAX_SOLDIER_NAMES; i++)
	{
		Text $= (i == 0 ? "" : ", ") $ Names[i];
	}
	if (Names.Length > MAX_SOLDIER_NAMES)
	{
		Text $= " +" $ (Names.Length - MAX_SOLDIER_NAMES);
	}
	return Text;
}

// ---------------------------------------------------------------- the actions

// The host's actions that apply now; a guest has none.
simulated function BuildActions()
{
	local CoopLobbyAction Entry;
	local bool bHosting;

	Actions.Length = 0;
	if (class'CoopRole'.static.IsGuest() || class'CoopRoster'.static.GuestSide())
	{
		return;
	}
	bHosting = class'CoopMenu'.static.ServerOpenOrPending();
	if (!bHosting)
	{
		Entry.Action = 'host';
		Entry.Label = "Host co-op";
		Entry.bDisabled = false;
		Entry.Why = "";
		Actions.AddItem(Entry);
	}
	Entry = SteamAction(class'CoopMenu'.static.CurrentSteamButtonState(), bHosting);
	if (Entry.Action != '')
	{
		Actions.AddItem(Entry);
	}
	if (bHosting)
	{
		Entry.Action = 'dialog';
		Entry.Label = "Address and mission turns";
		Entry.bDisabled = false;
		Entry.Why = "";
		Actions.AddItem(Entry);
	}
	// the host's choice of who plays each soldier from the next XCOM turn; nobody to give a soldier to while no guest is connected
	if (class'CoopMissionAssign'.static.CanAssign())
	{
		Entry.Action = 'assign';
		Entry.Label = "Assign soldiers";
		Entry.bDisabled = class'CoopRole'.default.ConnectedSlots.Length == 0;
		Entry.Why = Entry.bDisabled ? "No other player is connected" : "";
		Actions.AddItem(Entry);
	}
	// every guest's game sends its log into this game's Launch.log (CoopGuestLogLink); a debug action, hidden in play
	if (bHosting && class'CoopMenu'.default.bShowDebugTools)
	{
		Entry.Action = 'logs';
		Entry.Label = "Get guests' logs";
		Entry.bDisabled = class'CoopRole'.default.ConnectedSlots.Length == 0;
		Entry.Why = Entry.bDisabled ? "No guest is connected" : "";
		Actions.AddItem(Entry);
	}
	// a guest's wait in a mission has no time limit: the host ends it here as with the wait box's buttons
	if (class'CoopDropWait'.static.ShowTakeOver())
	{
		Entry.Action = 'takeover';
		Entry.Label = "Take over now";
		Entry.bDisabled = false;
		Entry.Why = "";
		Actions.AddItem(Entry);
	}
	if (class'CoopDropWait'.static.ShowStartWithout())
	{
		Entry.Action = 'startwithout';
		Entry.Label = class'CoopDropWait'.static.StartWithoutText(true);
		Entry.bDisabled = false;
		Entry.Why = "";
		Actions.AddItem(Entry);
	}
}

// The Steam row for a state of CoopMenu.SteamButtonState: none while Steam invites are off or Steam does not run; else
// "Invite a Steam friend" (a server over Steam: the invite window again; no server: host over Steam, then the window),
// "Switch to Steam invites" while the server is for direct IP and nobody joined, and off with the hosting dialog's
// reason while Steam starts the session or players are connected.
static function CoopLobbyAction SteamAction(name State, bool bHosting)
{
	local CoopLobbyAction Entry;

	if (State == 'Hidden')
	{
		return Entry;
	}
	Entry.Action = 'steam';
	Entry.Label = (State == 'Switch' && bHosting) ? "Switch to Steam invites" : "Invite a Steam friend";
	Entry.bDisabled = State != 'Invite' && State != 'Switch';
	Entry.Why = class'CoopHostScreen'.static.WhyOff(State);
	return Entry;
}

// The rows' labels and the actions as one string, to tell whether the lists need to be built again.
simulated function string Signature()
{
	local string S;
	local int i;

	for (i = 0; i < Rows.Length; i++)
	{
		S $= Rows[i].Desc $ ";";
	}
	S $= "#";
	for (i = 0; i < Actions.Length; i++)
	{
		S $= Actions[i].Action $ "|" $ Actions[i].Label $ "|" $ Actions[i].bDisabled $ ";";
	}
	return S;
}

// The player rows' right column as one string, to tell whether a row's text changed.
simulated function string Values()
{
	local string S;
	local int i;

	for (i = 0; i < Rows.Length; i++)
	{
		S $= Rows[i].Value $ ";";
	}
	return S;
}

// The player rows' new text in the rows on screen; a row whose clip does not exist yet reads it in FillPlayer.
simulated function ShowValues()
{
	local CoopListRow Row;
	local int i;

	for (i = 0; i < PlayerList.GetItemCount() && i < Rows.Length; i++)
	{
		Row = CoopListRow(PlayerList.GetItem(i));
		if (Row != none && Row.bIsInited)
		{
			Row.ShowValue(Rows[i].Desc, Rows[i].Value);
		}
	}
	BuiltValues = Values();
}

// The lists from the model, then the box around them. A row's text is set once its Flash clip exists (FillPlayer,
// FillAction). The selected action stays selected when it still shows; else the first one that is on.
simulated function BuildLists()
{
	local CoopListRow Row;
	local CoopActionRow ActionRow;
	local name Selected;
	local string WhyText;
	local int i, Select;

	if (ActionList.SelectedIndex >= 0 && ActionList.SelectedIndex < ActionList.GetItemCount())
	{
		Selected = CoopActionRow(ActionList.GetItem(ActionList.SelectedIndex)).Action;
	}
	PlayerList.ClearItems();
	for (i = 0; i < Rows.Length; i++)
	{
		Row = CoopListRow(PlayerList.CreateItem(class'CoopListRow'));
		Row.bAnimateOnInit = false;
		Row.metadataInt = i;
		Row.AddOnInitDelegate(FillPlayer);
		Row.InitListItem(name("CoopLobbyPlayer" $ i));
	}
	ActionList.ClearItems();
	Select = -1;
	for (i = 0; i < Actions.Length; i++)
	{
		ActionRow = CoopActionRow(ActionList.CreateItem(class'CoopActionRow'));
		ActionRow.bAnimateOnInit = false;
		ActionRow.metadataInt = i;
		ActionRow.Action = Actions[i].Action;
		ActionRow.OnAction = RunAction;
		ActionRow.AddOnInitDelegate(FillAction);
		ActionRow.InitListItem(name("CoopLobbyAction" $ i));
		if (!Actions[i].bDisabled && (Select < 0 || Actions[i].Action == Selected))
		{
			Select = i;
		}
		if (Actions[i].Why != "")
		{
			WhyText = Actions[i].Why;
		}
	}
	if (Select >= 0)
	{
		ActionList.SetSelectedIndex(Select, true);
	}
	Why.SetHTMLText(WhyText == "" ? "" : class'CoopPanelStyle'.static.Styled(WhyText, 18, NORMAL_COLOUR));
	Layout(WhyText != "");
	Built = Signature();
	BuiltValues = Values();
}

// The box is as tall as what it shows, in the middle of the screen: the title, the lobby, the actions, the line that
// says why one is off, Close.
simulated function Layout(bool bWhy)
{
	local int RowH, H, Y;

	RowH = class'CoopPanelStyle'.const.LIST_ROW_H;
	H = LIST_Y + Rows.Length * RowH + (Actions.Length > 0 ? ACTIONS_GAP + Actions.Length * RowH : 0) + (bWhy ? WHY_H : 0)
		+ BUTTON_GAP + BUTTON_H + BOTTOM_PAD;
	BoxY = (class'UIMovie'.default.UI_RES_Y - H) / 2;
	BoxFrame.SetPosition(BoxX, BoxY);
	BoxFrame.SetSize(BOX_W, H);
	Header.SetPosition(BoxX + PAD, BoxY + HEADER_Y);
	Y = BoxY + LIST_Y;
	PlayerList.SetPosition(BoxX + PAD, Y);
	PlayerList.SetHeight(Rows.Length * RowH);
	Y += Rows.Length * RowH;
	if (Actions.Length > 0)
	{
		Y += ACTIONS_GAP;
		ActionList.SetPosition(BoxX + PAD, Y);
		ActionList.SetHeight(Actions.Length * RowH);
		Y += Actions.Length * RowH;
	}
	Why.SetPosition(BoxX + PAD, Y + 4);
	Why.SetVisible(bWhy);
	if (bWhy)
	{
		Y += WHY_H;
	}
	CloseButton.SetPosition(BoxX + BOX_W - PAD - CLOSE_W, Y + BUTTON_GAP);
}

simulated function FillPlayer(UIPanel Panel)
{
	local CoopListRow Row;

	Row = CoopListRow(Panel);
	if (Row != none && Row.metadataInt < Rows.Length)
	{
		Row.ShowValue(Rows[Row.metadataInt].Desc, Rows[Row.metadataInt].Value);
	}
}

simulated function FillAction(UIPanel Panel)
{
	local CoopActionRow Row;

	Row = CoopActionRow(Panel);
	if (Row != none && Row.metadataInt < Actions.Length)
	{
		Row.UpdateDataDescription(class'CoopChat'.static.Escape(Caps(Actions[Row.metadataInt].Label)));
		Row.SetDisabled(Actions[Row.metadataInt].bDisabled, Actions[Row.metadataInt].Why);
	}
}

simulated function RunAction(name Action)
{
	`log("co-op screen: action" @ Locs(string(Action)),, 'CoopMenu');
	switch (Action)
	{
	case 'host':
		HostNow();
		break;
	case 'steam':
		class'CoopMenu'.static.SteamFromAvenger();
		Refresh();
		break;
	case 'dialog':
		class'CoopMenu'.static.OpenHostScreen();
		break;
	case 'assign':
		class'CoopAssignScreen'.static.Open();
		break;
	case 'logs':
		class'CoopGuestLogLink'.static.AskGuests();
		break;
	case 'takeover':
		class'CoopDropWait'.static.TakeOverAll();
		Refresh();
		break;
	case 'startwithout':
		class'CoopDropWait'.static.StartWithoutAll();
		Refresh();
		break;
	}
}

// Host co-op: back to the game first, with the world running (the pause menu paused it), then host and show the hosting
// dialog over the game, as on the Avenger before the pause menu had this screen.
simulated function HostNow()
{
	local UIPauseMenu Menu;

	Menu = UIPauseMenu(Movie.Pres.ScreenStack.GetScreen(class'UIPauseMenu'));
	CloseScreen();
	if (Menu != none)
	{
		Menu.Show();         // OnUCancel closes only a menu it can see; this screen hid it
		Menu.OnUCancel();
	}
	class'CoopMenu'.static.HostAndShow();
}

// The test harness (@coopaction): the click on the open screen's row of Action. False while no row has it, or it is off.
static function bool Click(Actor AnyActor, name Action)
{
	local CoopLobbyScreen Screen;
	local int i;

	foreach AnyActor.AllActors(class'CoopLobbyScreen', Screen)
	{
		Screen.Refresh();
		for (i = 0; i < Screen.Actions.Length; i++)
		{
			if (Screen.Actions[i].Action == Action && !Screen.Actions[i].bDisabled)
			{
				Screen.RunAction(Action);
				return true;
			}
		}
	}
	return false;
}

// ---------------------------------------------------------------- input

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
	// the actions take the arrows, Enter and A, as the game's own list screens forward them to their list
	if (ActionList.GetItemCount() > 0 && CheckInputIsReleaseOrDirectionRepeat(cmd, arg) && ActionList.OnUnrealCommand(cmd, arg))
	{
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
	bAlwaysTick = true;
}
