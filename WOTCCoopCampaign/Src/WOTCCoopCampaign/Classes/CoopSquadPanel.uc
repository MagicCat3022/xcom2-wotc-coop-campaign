//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadPanel.uc
//  PURPOSE: The squad view, on CoopHUDScreen: a guest on the Avenger while the host picks the squad sees who is
//           picking and the squad so far (CoopSquadView) in a framed panel: the game's panel header over a list of one
//           row per soldier, in the order the host's screen shows them, each with its owner at the right. A soldier of this
//           player's own has a Loadout button in place of the owner (CoopSquadLend) when the host's Squad Select is not the
//           game's own (CoopSquadView.Replaced); with the game's own, a last row opens a Squad Select of the guest's own
//           (CoopGuestSquadSelect), where the guest changes its loadouts. The guest opens it when it wants to: a Squad
//           Select over the Avenger takes the whole screen, and the guest may be in a room or the Armory. The buttons are
//           missing on the Geoscape and while this player follows another one.
//---------------------------------------------------------------------------------------
class CoopSquadPanel extends UIPanel;

const BOX_X = 40;
const BOX_Y = 250;
const BOX_W = 560;
const PAD = 20;               // the list's inset from the frame's sides
const HEADER_Y = 14;
const LIST_Y = 86;            // under the header and its label line
const BOTTOM_PAD = 14;
const MAX_LABEL = 50;         // the characters of the header's label line that fit its width
const OPEN_LABEL = "Your loadouts";
const OPEN_BUTTON = "Open Squad Select";
const ROW_OPEN = -1;          // RowUnit of the row with the button that opens the guest's Squad Select

var UIBGBox BG;
var UIX2PanelHeader Head;
var UIList List;
var string Shown;
var string HeadShown;
var array<string> RowLabel;    // the rows being shown: what each reads (the host's line), the owner at its right,
var array<string> RowOwner;
var array<int> RowUnit;        // and the soldier whose loadout its button opens (0: no button; ROW_OPEN: the Open Squad Select row)

simulated function CoopSquadPanel InitSquad()
{
	InitPanel('CoopSquad');
	BG = class'CoopPanelStyle'.static.Frame(self, 'CoopSquadBox', BOX_X, BOX_Y, BOX_W, LIST_Y + BOTTOM_PAD);
	Head = class'CoopPanelStyle'.static.Header(self, 'CoopSquadHeader', "SQUAD", "", BOX_X + PAD, BOX_Y + HEADER_Y, BOX_W - 2 * PAD);
	List = Spawn(class'UIList', self);
	List.bAnimateOnInit = false;
	List.bSelectFirstAvailable = false;
	List.ItemPadding = class'CoopPanelStyle'.const.LIST_ROW_PAD;
	List.InitList('CoopSquadList', BOX_X + PAD, BOX_Y + LIST_Y, BOX_W - 2 * PAD, class'CoopPanelStyle'.const.LIST_ROW_H);
	BG.Hide();
	Head.Hide();
	List.Hide();
	return self;
}

// The host's line "Rk. Name  <font color='#X'>Owner</font>" as the row's label ("Rk. Name") and the owner's HTML
// (the font tag on, "" for a soldier nobody owns).
static function SplitLine(string Line, out string Label, out string OwnerHtml)
{
	local int At;

	At = InStr(Line, "  <font");
	if (At == INDEX_NONE)
	{
		Label = Line;
		OwnerHtml = "";
		return;
	}
	Label = Left(Line, At);
	OwnerHtml = Mid(Line, At + 2);
}

// The header's second line: who picks the squad. The line has room for about 50 characters (the header's width), so a
// long name ends in "...".
static function string HeaderLabel(string Host)
{
	local string Line;

	Line = Host @ "is picking the squad";
	return Len(Line) > MAX_LABEL ? Left(Line, MAX_LABEL - 3) $ "..." : Line;
}

// The soldier among OwnNames whose name Label shows (that one is then taken: two soldiers may share a name), as its
// index there, or INDEX_NONE.
static function int OwnIndexOf(string Label, out array<string> OwnNames)
{
	local int i;

	for (i = 0; i < OwnNames.Length; i++)
	{
		if (OwnNames[i] != "" && OwnNames[i] == Label)
		{
			OwnNames[i] = "";
			return i;
		}
	}
	return INDEX_NONE;
}

// The squad so far, and the Loadout buttons of the guest's own soldiers in it.
simulated function ShowSquadView()
{
	local array<string> Parts, OwnNames;
	local array<int> Own, OwnIds;
	local UIScreen Top;
	local XComGameState_Unit Unit;
	local UIMechaListItem Item;
	local string S, Key, Label, OwnerHtml, Title;
	local int i, At, Count;
	local bool bOpen;

	S = "";
	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	if (class'CoopRoster'.static.GuestSide() && Top != none)
	{
		S = class'CoopSquadView'.static.Current();
	}
	if (S != "" && !Top.IsA('UIStrategyMap') && !class'CoopFollow'.static.IsFollowing())
	{
		if (class'CoopSquadView'.static.Replaced())
		{
			Own = class'CoopSquadLend'.static.OwnSquadSoldiers();
		}
		else
		{
			bOpen = true;
		}
	}
	Key = S $ (bOpen ? "^open" : "");
	for (i = 0; i < Own.Length; i++)
	{
		Key $= "#" $ Own[i];
	}
	// the header and the list take text and rows once their Flash clips exist
	if (Key == Shown || !Head.bIsInited || !List.bIsInited)
	{
		return;
	}
	Shown = Key;
	List.ClearItems();
	RowLabel.Length = 0;
	RowOwner.Length = 0;
	RowUnit.Length = 0;
	if (S == "")
	{
		BG.Hide();
		Head.Hide();
		List.Hide();
		return;
	}
	for (i = 0; i < Own.Length; i++)
	{
		Unit = Own[i] > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Own[i])) : none;
		OwnNames.AddItem(Unit != none ? Repl(Unit.GetName(eNameType_RankFull), "|", "/") : "");
		OwnIds.AddItem(Own[i]);
	}
	ParseStringIntoArray(S, Parts, "|", false);
	for (i = 0; i < Parts.Length; i++)
	{
		SplitLine(Parts[i], Label, OwnerHtml);
		At = OwnIndexOf(Label, OwnNames);
		RowLabel.AddItem(Label);
		RowOwner.AddItem(OwnerHtml);
		RowUnit.AddItem(At == INDEX_NONE ? 0 : OwnIds[At]);
		if (At != INDEX_NONE)
		{
			Count++;
		}
	}
	if (bOpen)
	{
		RowLabel.AddItem(OPEN_LABEL);
		RowOwner.AddItem("");
		RowUnit.AddItem(ROW_OPEN);
	}
	Title = HeaderLabel(class'CoopRoster'.static.ShortName(class'XComGameState_CoopCampaign'.const.SLOT_HOST));
	for (i = 0; i < RowLabel.Length; i++)
	{
		Item = UIMechaListItem(List.CreateItem(class'CoopListRow'));
		Item.bAnimateOnInit = false;
		Item.metadataInt = i;
		Item.AddOnInitDelegate(FillRow);
		Item.InitListItem(name("CoopSquadRow" $ i), BOX_W - 2 * PAD, 340);
	}
	List.SetHeight(RowLabel.Length * class'CoopPanelStyle'.const.LIST_ROW_H);
	BG.SetHeight(LIST_Y + RowLabel.Length * class'CoopPanelStyle'.const.LIST_ROW_H + BOTTOM_PAD);
	BG.Show();
	Head.Show();
	List.Show();
	// the header's clip takes its label only at its start (a label sent later never shows): a new label, a new header
	if (Title != HeadShown)
	{
		HeadShown = Title;
		Head.Remove();
		Head = class'CoopPanelStyle'.static.Header(self, 'CoopSquadHeader', "SQUAD", Title, BOX_X + PAD, BOX_Y + HEADER_Y, BOX_W - 2 * PAD);
	}
	`log("squad view shown:" @ Repl(Key, "|", " / ") @ "loadout buttons=" $ Count @ "open button=" $ bOpen
		@ "replaced=" $ class'CoopSquadView'.static.Replaced(),, 'CoopHUD');
}

// A row's text, once its clip exists: the soldier and the owner, or the soldier and its Loadout button.
simulated function FillRow(UIPanel Panel)
{
	local CoopListRow Item;

	Item = CoopListRow(Panel);
	if (Item == none || Item.metadataInt >= RowLabel.Length)
	{
		return;
	}
	if (RowUnit[Item.metadataInt] == ROW_OPEN)
	{
		Item.ShowButton(RowLabel[Item.metadataInt], OPEN_BUTTON, OnOpenClicked);
	}
	else if (RowUnit[Item.metadataInt] > 0)
	{
		Item.ShowButton(RowLabel[Item.metadataInt], "Loadout", OnLoadoutClicked);
	}
	else
	{
		Item.ShowValue(RowLabel[Item.metadataInt], RowOwner[Item.metadataInt]);
	}
}

// The guest's own Squad Select opens over its screen (it says why in the log when it does not)
simulated function OnOpenClicked(UIButton Button)
{
	`log("squad view: open Squad Select clicked",, 'CoopHUD');
	class'CoopGuestSquadSelect'.static.Open();
}

// A guest's loadout of its own soldier, as Squad Select's loadout button opens it on the host. Its screen asks for
// control (CoopEditGate), which the host in Squad Select lends (CoopSquadLend).
simulated function OnLoadoutClicked(UIButton Button)
{
	local StateObjectReference UnitRef;
	local UIMechaListItem Item;

	Item = UIMechaListItem(Button.ParentPanel);
	if (Item == none || Item.metadataInt >= RowUnit.Length || RowUnit[Item.metadataInt] <= 0 || `HQPRES == none)
	{
		return;
	}
	UnitRef.ObjectID = RowUnit[Item.metadataInt];
	`log("squad view: loadout of soldier" @ UnitRef.ObjectID @ "opened",, 'CoopHUD');
	`HQPRES.UIArmory_Loadout(UnitRef);
}
