//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadPanel.uc
//  PURPOSE: The squad view, on CoopHUDScreen: a guest on the Avenger while the host picks the squad sees the mission
//           and the squad so far (CoopSquadView) in a framed panel: the game's panel header over a list of one row per
//           soldier, in the order the host's screen shows them, each with its owner at the right. A soldier of this
//           player's own has a Loadout button in place of the owner (CoopSquadLend); the button is missing on the
//           Geoscape and while this player follows another one.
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

var UIBGBox BG;
var UIX2PanelHeader Head;
var UIList List;
var string Shown;
var string HeadShown;
var array<string> RowLabel;    // the rows being shown: what each reads (the host's line), the owner at its right,
var array<string> RowOwner;
var array<int> RowUnit;        // and the soldier whose loadout its button opens (0: no button)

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

// The host's line "1. Rk. Name  <font color='#X'>Owner</font>" as the row's label ("1. Rk. Name") and the owner's HTML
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

// The header's second line: who picks the squad and for which mission. The line has room for about 50 characters
// (the header's width), so a long mission name ends in "...".
static function string HeaderLabel(string Host, string Mission)
{
	local string Line;

	Line = Host @ "is picking";
	if (Mission != "")
	{
		Line @= "-" @ Mission;
	}
	return Len(Line) > MAX_LABEL ? Left(Line, MAX_LABEL - 3) $ "..." : Line;
}

// The soldier's name in a label: what follows the number ("1. Rk. Name" gives "Rk. Name").
static function string SoldierName(string Label)
{
	local int At;

	At = InStr(Label, ". ");
	return At == INDEX_NONE ? Label : Mid(Label, At + 2);
}

// The soldier among OwnNames whose name Label shows (that one is then taken: two soldiers may share a name), as its
// index there, or INDEX_NONE.
static function int OwnIndexOf(string Label, out array<string> OwnNames)
{
	local int i;

	for (i = 0; i < OwnNames.Length; i++)
	{
		if (OwnNames[i] != "" && OwnNames[i] == SoldierName(Label))
		{
			OwnNames[i] = "";
			return i;
		}
	}
	return INDEX_NONE;
}

// The mission and the squad so far, and the Loadout buttons of the guest's own soldiers in it.
simulated function ShowSquadView()
{
	local array<string> Parts, OwnNames;
	local array<int> Own, OwnIds;
	local UIScreen Top;
	local XComGameState_Unit Unit;
	local UIMechaListItem Item;
	local string S, Key, Label, OwnerHtml, Title;
	local int i, At, Count;

	S = "";
	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	if (class'CoopRoster'.static.GuestSide() && Top != none)
	{
		S = class'CoopSquadView'.static.Current();
	}
	if (S != "" && !Top.IsA('UIStrategyMap') && !class'CoopFollow'.static.IsFollowing())
	{
		Own = class'CoopSquadLend'.static.OwnSquadSoldiers();
	}
	Key = S;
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
	for (i = 1; i < Parts.Length; i++)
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
	Title = HeaderLabel(class'CoopRoster'.static.ShortName(class'XComGameState_CoopCampaign'.const.SLOT_HOST), Parts[0]);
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
	`log("squad view shown:" @ Repl(Key, "|", " / ") @ "loadout buttons=" $ Count,, 'CoopHUD');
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
	if (RowUnit[Item.metadataInt] > 0)
	{
		Item.ShowButton(RowLabel[Item.metadataInt], "Loadout", OnLoadoutClicked);
	}
	else
	{
		Item.ShowValue(RowLabel[Item.metadataInt], RowOwner[Item.metadataInt]);
	}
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
