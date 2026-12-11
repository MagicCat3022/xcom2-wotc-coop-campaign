//---------------------------------------------------------------------------------------
//  FILE:    CoopAssignScreen.uc
//  PURPOSE: ASSIGN SOLDIERS: the host of a mission picks who plays a soldier from the start of the next XCOM turn
//           (CoopLobbyScreen's "Assign soldiers" row, the co-op screen of the pause menu). In the game's framed panel
//           (CoopPanelStyle), one list of the game's two-column rows (CoopPickRow) in two steps:
//             soldiers: each soldier the host can give (CoopMissionAssign.CanAssignUnit), the squad's first, with the
//               name at the left and, at the right, the player who plays it now. A request that waits for the next XCOM
//               turn (CoopMissionAssign.PendingOwner) reads "Ann now, Bob next XCOM turn" in the warning yellow, so it
//               stands apart from what is in force. A pick opens the soldier's players;
//             players: the host and each player of the roster for the soldier picked. The one who plays the soldier
//               now is not offered, unless a request waits: the pick of that player cancels it. A player the soldier
//               cannot go to (CoopMissionAssign.CanAssignTo) shows why, dimmed. A pick opens the game's question
//               (CoopAssignGive); Give records the request and the screen shows the soldiers again.
//           The list follows the game each half second, also while the pause menu pauses the world (bAlwaysTick): a
//           soldier that died or left, a player that dropped, a request taken or dropped (CoopMissionAssign). Escape,
//           B and the right mouse button go a step back, from the soldiers they close the screen. The screen keeps
//           nothing: the requests live in CoopMissionAssign, who plays whom in the soldiers' owners.
//---------------------------------------------------------------------------------------
class CoopAssignScreen extends UIScreen;

const BOX_W = 900;
const PAD = 40;              // the box's inset to the header, rows and buttons
const HEADER_Y = 20;
const LIST_Y = 100;          // the list's top, in the box
const NOTE_H = 34;           // what the line under the list adds
const BUTTON_GAP = 16;
const BUTTON_H = 36;
const BOTTOM_PAD = 24;
const CLOSE_W = 200;
const MAX_ROWS = 12;
const REFRESH_SECONDS = 0.5;
const HEADER_TITLE = "ASSIGN SOLDIERS";
const SOLDIERS_LABEL = "Pick a soldier to give to another player.";
const EMPTY_NOTE = "No soldier can change hands right now.";
const NOT_SENT = "not sent";
const WAITING_COLOUR = "FDCE2B";         // the game's warning yellow, as the Squad Select strip's GIVE (CoopSlotOwner)
const SELECTED_COLOUR = "000101";        // text on the selected row's cyan (CoopJoinScreen)
const SELECTED_NOTE_COLOUR = "2E3E3E";

struct CoopAssignLine
{
	var int Id;              // a soldier's object ID, a player's slot
	var string Label;        // the left column: the soldier's name, the player's name
	var int Now;             // soldiers: the player who plays it now
	var int Next;            // soldiers: the player a request gives it to at the next XCOM turn, -1 for none
	var string State;        // players: what the row says, "" for nothing
	var bool bWaiting;       // players: this is the player a request gives the soldier to
	var bool bOff;           // players: the row does nothing
};

var array<CoopAssignLine> Lines;
var array<string> Sent;       // the right column last sent to each row on screen
var string StepLabel;         // the line under the title
var string StepNote;          // the muted line under the list: why it is empty
var string ShownLabel;        // the line under the title, as sent to the header
var string Built;             // Signature of the list on screen
var string LoggedLines;
var int PickedUnit;           // 0: the soldiers; else the object ID of the soldier whose player the host picks
var int ShownUnit;            // PickedUnit when the list on screen was built
var int KeepUnit;             // the soldier the host picked last: selected when the soldiers show again
var UIBGBox BoxFrame;
var UIX2PanelHeader Header;
var UIList PickList;
var UIText NoteText;
var UIButton CloseButton;
var int BoxX, BoxY;

// ---------------------------------------------------------------- opening

// The screen over the co-op screen, for the host of a mission; open already, it stays.
static function Open()
{
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack.IsInStack(class'CoopAssignScreen') || !class'CoopMissionAssign'.static.CanAssign())
	{
		return;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopAssignScreen', Pres));
}

// The soldiers again, as after a Give (CoopAssignGive): the request shows in the soldier's row.
static function ShowSoldiers()
{
	local CoopAssignScreen Screen;

	Screen = CoopAssignScreen(`SCREENSTACK.GetScreen(class'CoopAssignScreen'));
	if (Screen != none)
	{
		Screen.PickedUnit = 0;
		Screen.Refresh();
	}
}

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;

	super.InitScreen(InitController, InitMovie, InitName);
	Fill = Spawn(class'UIPanel', self).InitPanel('CoopAssignFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	BoxX = (class'UIMovie'.default.UI_RES_X - BOX_W) / 2;
	BoxFrame = class'CoopPanelStyle'.static.Frame(self, 'CoopAssignBox', BoxX, 0, BOX_W, LIST_Y);
	Header = class'CoopPanelStyle'.static.Header(self, 'CoopAssignTitle', HEADER_TITLE, SOLDIERS_LABEL, BoxX + PAD, HEADER_Y, BOX_W - 2 * PAD);
	ShownLabel = SOLDIERS_LABEL;
	PickList = class'CoopPanelStyle'.static.NewList(self, 'CoopAssignList', BoxX + PAD, LIST_Y, BOX_W - 2 * PAD, MAX_ROWS);
	PickList.OnSelectionChanged = OnSelectionChanged;
	// the rows go in once the list's clip exists, then follow the timer
	PickList.AddOnInitDelegate(ListInited);
	NoteText = Spawn(class'UIText', self).InitText('CoopAssignNote');
	NoteText.SetWidth(BOX_W - 2 * PAD);
	CloseButton = Spawn(class'UIButton', self);
	CloseButton.SetResizeToText(false);
	CloseButton.InitButton('CoopAssignClose', "Close", OnCloseClicked);
	CloseButton.SetWidth(CLOSE_W);
	`log("assign screen: opened",, 'CoopMenu');
	Refresh();
	SetTimer(REFRESH_SECONDS, true, nameof(Refresh));
}

simulated function ListInited(UIPanel Panel)
{
	Refresh();
}

// ---------------------------------------------------------------- the model

simulated function Refresh()
{
	local string Text, RightText;
	local int i;

	BuildModel();
	if (StepLabel != ShownLabel && Header.bIsInited)
	{
		ShownLabel = StepLabel;
		class'CoopPanelStyle'.static.SetHeaderText(Header, HEADER_TITLE, StepLabel);
	}
	if (PickList.bIsInited && Signature() != Built)
	{
		BuildList();
	}
	for (i = 0; i < Lines.Length; i++)
	{
		RightText = class'CoopFormat'.static.PlainText(RightHtml(Lines[i], false));
		Text $= (i == 0 ? "" : " | ") $ Lines[i].Label $ (RightText == "" ? "" : ": " $ RightText);
	}
	Text = (PickedUnit == 0 ? "soldiers" : "players") $ ":" @ (Text == "" ? StepNote : Text);
	if (Text != LoggedLines)
	{
		LoggedLines = Text;
		`log("assign screen" @ Text,, 'CoopMenu');
	}
}

// The soldiers, or the players of the soldier picked.
simulated function BuildModel()
{
	local XComGameState_Unit Unit;

	Lines.Length = 0;
	StepNote = "";
	if (PickedUnit != 0)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PickedUnit));
		if (Unit != none && class'CoopMissionAssign'.static.CanAssignUnit(Unit))
		{
			StepLabel = "Who plays" @ Unit.GetName(eNameType_RankFull) @ "from the start of the next XCOM turn?";
			BuildPlayers(Unit);
			return;
		}
		PickedUnit = 0;
	}
	StepLabel = SOLDIERS_LABEL;
	BuildSoldiers();
	StepNote = Lines.Length == 0 ? EMPTY_NOTE : "";
}

// The soldiers the host can give (CoopMissionAssign.CanAssignUnit): the squad's in the squad's order, then the rest in the
// order of their object IDs, such as a story soldier that joined the mission.
static function array<XComGameState_Unit> Assignable()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<XComGameState_Unit> Units;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ != none)
	{
		foreach XComHQ.Squad(Ref)
		{
			Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
			if (Unit != none && Units.Find(Unit) == INDEX_NONE && class'CoopMissionAssign'.static.CanAssignUnit(Unit))
			{
				Units.AddItem(Unit);
			}
		}
	}
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Units.Find(Unit) == INDEX_NONE && class'CoopMissionAssign'.static.CanAssignUnit(Unit))
		{
			Units.AddItem(Unit);
		}
	}
	return Units;
}

simulated function BuildSoldiers()
{
	local array<XComGameState_Unit> Units;
	local CoopAssignLine Line;
	local int i;

	Units = Assignable();
	for (i = 0; i < Units.Length && i < MAX_ROWS; i++)
	{
		Line.Id = Units[i].ObjectID;
		Line.Label = Units[i].GetName(eNameType_RankFull);
		Line.Now = class'CoopSharedTurn'.static.ControllerOfUnit(Units[i]);
		Line.Next = class'CoopMissionAssign'.static.PendingOwner(Units[i].ObjectID);
		Line.State = "";
		Line.bWaiting = false;
		Line.bOff = false;
		Lines.AddItem(Line);
	}
}

// One row for the host and one for each player the roster knows. Player Owner (CoopMissionAssign.CurrentOwner) is the
// one CoopMissionAssign.Queue takes a pick of as "keep": it cancels the request, and does nothing without one.
simulated function BuildPlayers(XComGameState_Unit Unit)
{
	local CoopAssignLine Line;
	local int Slot, Now, Owner, Next;
	local bool bCan;

	Now = class'CoopSharedTurn'.static.ControllerOfUnit(Unit);
	Owner = class'CoopMissionAssign'.static.CurrentOwner(Unit);
	Next = class'CoopMissionAssign'.static.PendingOwner(Unit.ObjectID);
	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		if (Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST
			&& class'CoopRoster'.static.StateOf(Slot) == class'CoopRoster'.const.PS_NONE)
		{
			continue;
		}
		bCan = class'CoopMissionAssign'.static.CanAssignTo(Slot);
		Line.Id = Slot;
		Line.Label = class'CoopRoster'.static.ShortName(Slot);
		Line.Now = Now;
		Line.Next = Next;
		Line.bWaiting = Slot == Next;
		if (Slot == Next)
		{
			Line.State = "next XCOM turn";
			Line.bOff = true;
		}
		else if (Slot == Owner)
		{
			Line.bOff = Next == class'CoopOwnership'.const.NO_OWNER || !bCan;
			if (Slot != Now)
			{
				Line.State = RosterText(Slot);
			}
			else
			{
				Line.State = Next == class'CoopOwnership'.const.NO_OWNER ? "plays now" : "plays now - pick to cancel the change";
			}
		}
		else
		{
			Line.bOff = !bCan;
			Line.State = Slot == Now ? "plays now" : (bCan ? "" : RosterText(Slot));
		}
		Lines.AddItem(Line);
	}
}

// Why a player is not offered: what the roster says of them.
static function string RosterText(int Slot)
{
	local string Text;

	Text = class'CoopRoster'.static.StateText(class'CoopRoster'.static.StateOf(Slot));
	return (Text == "" || Text == "connected") ? "not ready" : Text;
}

// The rows as one string, to tell whether the list needs to be built again.
simulated function string Signature()
{
	local string S;
	local int i;

	S = PickedUnit $ "#" $ StepNote $ "#";
	for (i = 0; i < Lines.Length; i++)
	{
		S $= Lines[i].Id $ "|" $ Lines[i].Label $ "|" $ Lines[i].Now $ "|" $ Lines[i].Next $ "|" $ Lines[i].State $ "|"
			$ Lines[i].bOff $ ";";
	}
	return S;
}

// ---------------------------------------------------------------- the rows

// The list from the model, then the box around it. A row's text goes in once its Flash clip exists (FillRow). The
// selected row stays selected when it shows again; else the first one that is on.
simulated function BuildList()
{
	local CoopPickRow Row;
	local int Keep, Select, i;

	Keep = -1;
	if (ShownUnit == PickedUnit && PickList.SelectedIndex >= 0 && PickList.SelectedIndex < PickList.GetItemCount())
	{
		Keep = CoopPickRow(PickList.GetItem(PickList.SelectedIndex)).PickId;
	}
	else if (PickedUnit == 0)
	{
		Keep = KeepUnit;
	}
	PickList.ClearItems();
	Sent.Length = 0;
	Sent.Length = Lines.Length;
	Select = -1;
	for (i = 0; i < Lines.Length; i++)
	{
		Sent[i] = NOT_SENT;
		Row = CoopPickRow(PickList.CreateItem(class'CoopPickRow'));
		Row.bAnimateOnInit = false;
		Row.metadataInt = i;
		Row.PickId = Lines[i].Id;
		Row.OnPick = Picked;
		Row.AddOnInitDelegate(FillRow);
		Row.InitListItem(name("CoopAssignRow" $ i));
		if (!Lines[i].bOff && (Select < 0 || Lines[i].Id == Keep))
		{
			Select = i;
		}
	}
	if (Select >= 0)
	{
		PickList.SetSelectedIndex(Select, true);
	}
	NoteText.SetHTMLText(StepNote == "" ? "" : class'CoopPanelStyle'.static.Styled(StepNote, 18, class'CoopPanelStyle'.const.NOTE_COLOUR));
	CloseButton.SetText(PickedUnit == 0 ? "Close" : "Back");
	Layout(StepNote != "");
	Built = Signature();
	ShownUnit = PickedUnit;
}

// The box is as tall as what it shows, in the middle of the screen: the title, the rows, the line that says why there
// are none, the button.
simulated function Layout(bool bNote)
{
	local int RowH, H, Y;

	RowH = class'CoopPanelStyle'.const.LIST_ROW_H;
	H = LIST_Y + Lines.Length * RowH + (bNote ? NOTE_H : 0) + BUTTON_GAP + BUTTON_H + BOTTOM_PAD;
	BoxY = (class'UIMovie'.default.UI_RES_Y - H) / 2;
	BoxFrame.SetPosition(BoxX, BoxY);
	BoxFrame.SetSize(BOX_W, H);
	Header.SetPosition(BoxX + PAD, BoxY + HEADER_Y);
	Y = BoxY + LIST_Y;
	PickList.SetPosition(BoxX + PAD, Y);
	PickList.SetHeight(Max(Lines.Length, 1) * RowH);
	Y += Lines.Length * RowH;
	NoteText.SetPosition(BoxX + PAD, Y + 4);
	NoteText.SetVisible(bNote);
	if (bNote)
	{
		Y += NOTE_H;
	}
	CloseButton.SetPosition(BoxX + BOX_W - PAD - CLOSE_W, Y + BUTTON_GAP);
}

simulated function FillRow(UIPanel Panel)
{
	local CoopPickRow Row;

	Row = CoopPickRow(Panel);
	if (Row != none && Row.metadataInt < Lines.Length)
	{
		ShowRow(Row, Row.metadataInt, Row.metadataInt == PickList.SelectedIndex);
	}
}

simulated function ShowRow(CoopPickRow Row, int i, bool bSelected)
{
	local string Html;

	Html = RightHtml(Lines[i], bSelected);
	Row.ShowValue(LeftHtml(Lines[i]), Html);
	Row.SetDisabled(Lines[i].bOff);
	Sent[i] = Html;
}

// The selection moved: the rows whose right column reads differently selected (a colour on the cyan would not read) get
// their new text.
simulated function OnSelectionChanged(UIList ContainerList, int ItemIndex)
{
	local CoopPickRow Row;
	local int i;

	for (i = 0; i < PickList.GetItemCount() && i < Lines.Length && i < Sent.Length; i++)
	{
		Row = CoopPickRow(PickList.GetItem(i));
		if (Row != none && Row.bIsInited && Sent[i] != RightHtml(Lines[i], i == ItemIndex))
		{
			ShowRow(Row, i, i == ItemIndex);
		}
	}
}

// The left column: the name in the game's body font. It has no colour of its own, so the row dims it when it is off and
// inverts it when it is selected.
simulated function string LeftHtml(CoopAssignLine Line)
{
	return class'CoopPanelStyle'.static.Sized(class'CoopChat'.static.Escape(Line.Label), 20);
}

// The right column. A soldier: who plays it, and while a request waits, who plays it from the next XCOM turn, in the
// warning yellow. A player: what the row says. bSelected: the row is the selected one, whose cyan takes dark text.
simulated function string RightHtml(CoopAssignLine Line, bool bSelected)
{
	local string Text;

	if (PickedUnit == 0)
	{
		Text = class'CoopRoster'.static.ShortName(Line.Now);
		if (Line.Next == class'CoopOwnership'.const.NO_OWNER)
		{
			return class'CoopPanelStyle'.static.Sized(class'CoopChat'.static.Escape(Text), 20);
		}
		if (Line.Next == Line.Now)
		{
			Text @= "now and next XCOM turn";
		}
		else
		{
			Text @= "now," @ class'CoopRoster'.static.ShortName(Line.Next) @ "next XCOM turn";
		}
		return class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Text), 20, bSelected ? SELECTED_COLOUR : WAITING_COLOUR);
	}
	if (Line.State == "")
	{
		return "";
	}
	if (Line.bWaiting)
	{
		return class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Line.State), 20, bSelected ? SELECTED_COLOUR : WAITING_COLOUR);
	}
	return class'CoopPanelStyle'.static.Styled(class'CoopChat'.static.Escape(Line.State), 18,
		bSelected ? SELECTED_NOTE_COLOUR : class'CoopPanelStyle'.const.NOTE_COLOUR);
}

// ---------------------------------------------------------------- the picks

simulated function Picked(int Id)
{
	local XComGameState_Unit Unit;

	if (PickedUnit == 0)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Id));
		if (Unit != none && class'CoopMissionAssign'.static.CanAssignUnit(Unit))
		{
			PickedUnit = Id;
			KeepUnit = Id;
			`log("assign screen: soldier" @ Id @ "picked",, 'CoopMenu');
		}
		Refresh();
		return;
	}
	PickPlayer(Id);
}

// A player for the soldier picked: the soldier's own player cancels its request; another one gets the question.
simulated function PickPlayer(int Slot)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PickedUnit));
	if (Unit == none || !class'CoopMissionAssign'.static.CanAssignUnit(Unit))
	{
		PickedUnit = 0;
	}
	else if (Slot == class'CoopMissionAssign'.static.CurrentOwner(Unit))
	{
		if (class'CoopMissionAssign'.static.Queue(PickedUnit, Slot))
		{
			PickedUnit = 0;
		}
	}
	else if (class'CoopMissionAssign'.static.CanAssignTo(Slot))
	{
		class'CoopAssignGive'.static.Ask(PickedUnit, Slot);
		return;
	}
	Refresh();
}

// ---------------------------------------------------------------- input

// A step back: from the players to the soldiers, from the soldiers out of the screen.
simulated function StepBack()
{
	if (PickedUnit != 0)
	{
		PickedUnit = 0;
		Refresh();
		return;
	}
	CloseScreen();
}

simulated function OnCloseClicked(UIButton Button)
{
	StepBack();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg)
		&& (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
			|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN))
	{
		StepBack();
		return true;
	}
	// the list takes the arrows, Enter and A, as the game's own list screens forward them to their list
	if (PickList.GetItemCount() > 0 && CheckInputIsReleaseOrDirectionRepeat(cmd, arg) && PickList.OnUnrealCommand(cmd, arg))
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
