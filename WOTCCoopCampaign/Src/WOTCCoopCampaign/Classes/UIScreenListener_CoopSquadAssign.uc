//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopSquadAssign.uc
//  PURPOSE: Squad select (vanilla and robojumper's, both are UISquadSelect): the host assigns
//           squad slots to players for this mission. Under the mission's REWARDS, and under its SITREP list when
//           it has one: two buttons side by side, "Slot N" picks the slot, "Player: Ann" gives that slot to the next player of
//           the campaign (CoopHostActions.AssignSquadSlot, one ordinary frame), and one line with every slot's
//           player, "1 Ann", "2 Ann", "3 Bob"... between middle dots, the picked slot bold and underlined. Slot N is
//           the N-th soldier from the left on the screen (ShownOrder). Guests see the assignment but cannot change
//           it. Only once the campaign has a co-op object.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopSquadAssign extends UIScreenListener;

const LEFT_X = 20;
const BUTTONS_Y = 300;    // below the mission's REWARDS (UISquadSelectMissionInfo)
const SITREP_TOP = 64;    // the SITREP header and its rule, shown under REWARDS when the mission has sitreps
const SITREP_LINE = 30;   // each sitrep's line under the header
const LINE_W = 470;
const BUTTON_GAP = 8;     // between the Slot and the Player button
const MIN_BUTTON_W = 150; // the game's button is never narrower (lab runs: "OK", "Close", "Slot 1" all 150)

var int SelectedSquadSlot;    // the picked slot's place on the screen: 0 for the leftmost soldier

event OnInit(UIScreen Screen)
{
	local UIButton SlotButton, OwnerButton;
	local UIText Line;
	local int Y;

	if (!class'CoopRole'.static.CoopActive() || UISquadSelect(Screen) == none)
	{
		return;
	}
	SelectedSquadSlot = 0;
	Y = ControlsY(UISquadSelect(Screen).m_kMissionInfo.SitRepText);
	SlotButton = Screen.Spawn(class'UIButton', Screen);
	SlotButton.InitButton('CoopAssignSlot', SlotLabel(), OnSlotClicked);
	SlotButton.AnchorTopLeft();
	SlotButton.SetPosition(LEFT_X, Y);
	SlotButton.OnSizeRealized = PlaceOwner;
	OwnerButton = Screen.Spawn(class'UIButton', Screen);
	OwnerButton.InitButton('CoopAssignOwner', OwnerLabel(Screen), OnOwnerClicked);
	OwnerButton.AnchorTopLeft();
	OwnerButton.SetPosition(OwnerX(LEFT_X, MIN_BUTTON_W), Y);    // moved again when the Slot button reports its size
	if (!class'CoopRole'.static.IsHost())
	{
		OwnerButton.SetDisabled(true);
	}
	Line = Screen.Spawn(class'UIText', Screen);
	Line.InitText('CoopAssignLine', "");
	Line.AnchorTopLeft();
	Line.SetPosition(LEFT_X, Y + 44);
	Line.SetWidth(LINE_W);
	Refresh(Screen);
	// a guest sees the host's changes, which arrive in merges
	Screen.SetTimer(1.0f, true, nameof(RefreshShown), self);
}

// The top of the buttons: under REWARDS, and under the mission's sitreps (UISquadSelect.UpdateSitRep: one line
// each, joined by "\n"; none when the text is empty).
static function int ControlsY(string SitRepText)
{
	if (SitRepText == "")
	{
		return BUTTONS_Y;
	}
	return BUTTONS_Y + SITREP_TOP + SITREP_LINE * (1 + Len(SitRepText) - Len(Repl(SitRepText, "\n", "")));
}

function int SquadSize()
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return Max(1, Max((Coop != none) ? Coop.SquadSlotOwner.Length : 0, `XCOMHQ.Squad.Length));
}

// The squad indices of Squad Select's soldiers left to right on the screen, then the squad's other indices below
// Size. The game's Squad Select stands its soldiers in UISquadSelect.SlotListOrder (squad indices 4, 1, 0, 2, 3, 5;
// 1, 0, 2, 3 for four: the first two in the middle), and each item of its list holds its soldier's squad index
// (UISquadSelect_ListItem.SlotIndex). Without that list on screen (robojumper's draws its own): the squad's order.
static function array<int> ShownOrder(UISquadSelect Screen, int Size)
{
	local UISquadSelect_ListItem Item;
	local array<int> Shown;
	local int i;

	if (Screen != none && Screen.m_kSlotList != none && Screen.m_kSlotList.bIsVisible)
	{
		for (i = 0; i < Screen.m_kSlotList.ItemCount; i++)
		{
			Item = UISquadSelect_ListItem(Screen.m_kSlotList.GetItem(i));
			if (Item != none)
			{
				AddShown(Shown, Item.SlotIndex, Item.bIsVisible, Item.bDisabled);
			}
		}
	}
	return SlotOrder(Shown, Size);
}

// Adds a list item's squad index to Shown when the item stands on the screen as a soldier's slot: not a hidden item,
// nor a disabled one (UISquadSelect.UpdateData disables an extra slot the player has not unlocked and hides one that
// only keeps the list aligned; neither holds a soldier's squad index).
static function AddShown(out array<int> Shown, int SlotIndex, bool bVisible, bool bDisabled)
{
	if (bVisible && !bDisabled)
	{
		Shown.AddItem(SlotIndex);
	}
}

// Shown (squad indices in their order on the screen) without indices from Size on and without repeats, then every
// other index below Size in its order.
static function array<int> SlotOrder(array<int> Shown, int Size)
{
	local array<int> Order;
	local int Index;

	foreach Shown(Index)
	{
		if (Index >= 0 && Index < Size && Order.Find(Index) == INDEX_NONE)
		{
			Order.AddItem(Index);
		}
	}
	for (Index = 0; Index < Size; Index++)
	{
		if (Order.Find(Index) == INDEX_NONE)
		{
			Order.AddItem(Index);
		}
	}
	return Order;
}

// The squad index of the picked slot.
function int SelectedIndex(UIScreen Screen)
{
	local array<int> Order;

	Order = ShownOrder(UISquadSelect(Screen), SquadSize());
	return Order[Clamp(SelectedSquadSlot, 0, Order.Length - 1)];
}

function string SlotLabel()
{
	return "Slot" @ (SelectedSquadSlot + 1);
}

function string OwnerLabel(UIScreen Screen)
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return PlayerText((Coop != none) ? Coop.OwnerOfSquadSlot(SelectedIndex(Screen)) : 0);
}

// The Player button's text: "Player: Ann", "Player: nobody". The short name alone, in Flash HTML, as the Armory's Owner
// row says it (CoopOwnerRow.OwnerText): the colored line under the buttons tells two players of one name apart.
static function string PlayerText(int Slot)
{
	if (Slot == class'CoopOwnership'.const.NO_OWNER)
	{
		return "Player: nobody";
	}
	return "Player:" @ class'CoopChat'.static.Escape(class'CoopRoster'.static.ShortName(Slot));
}

// The left edge of the Player button: right of the Slot button, which the game sizes to its text (never under 150).
static function int OwnerX(int SlotX, int SlotWidth)
{
	return SlotX + SlotWidth + BUTTON_GAP;
}

// The Slot button's text changed size: the Player button follows it.
function PlaceOwner()
{
	local UIScreen Screen;
	local UIPanel SlotButton, OwnerButton;

	Screen = `SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect');
	if (Screen == none)
	{
		return;
	}
	SlotButton = Screen.GetChildByName('CoopAssignSlot', false);
	OwnerButton = Screen.GetChildByName('CoopAssignOwner', false);
	if (SlotButton != none && OwnerButton != none)
	{
		OwnerButton.SetX(OwnerX(SlotButton.X, SlotButton.Width));
	}
}

function Refresh(UIScreen Screen)
{
	local UIButton Button;
	local UIText Line;

	Button = UIButton(Screen.GetChildByName('CoopAssignSlot', false));
	if (Button != none)
	{
		Button.SetText(SlotLabel());
	}
	Button = UIButton(Screen.GetChildByName('CoopAssignOwner', false));
	if (Button != none)
	{
		Button.SetText(OwnerLabel(Screen));
	}
	Line = UIText(Screen.GetChildByName('CoopAssignLine', false));
	if (Line != none)
	{
		Line.SetHTMLText("<font size='20'>" $ SlotLine(ShownOrder(UISquadSelect(Screen), SquadSize()), SelectedSquadSlot) $ "</font>");
	}
}

function RefreshShown()
{
	local UIScreen Screen;

	Screen = `SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect');
	if (Screen != none)
	{
		Refresh(Screen);
	}
}

// Each squad slot in Order (squad indices, left to right on the screen) as "1 Ann", its place and its player's name in
// the player's color, between middle dots (Chr(183)); the slot at place Selected bold and underlined (the game's font
// draws bold at this size much like regular).
static function string SlotLine(array<int> Order, int Selected)
{
	local XComGameState_CoopCampaign Coop;
	local string Out, Entry;
	local int i, Owner;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	for (i = 0; i < Order.Length; i++)
	{
		Owner = (Coop != none) ? Coop.OwnerOfSquadSlot(Order[i]) : 0;
		Entry = (i + 1) @ "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Owner) $ "'>"
			$ Repl(Repl(class'CoopRoster'.static.ShortName(Owner), "&", "&amp;"), "<", "&lt;") $ "</font>";
		Out $= (i == 0 ? "" : " " $ Chr(183) $ " ") $ (i == Selected ? "<b><u>" $ Entry $ "</u></b>" : Entry);
	}
	return Out;
}

function OnSlotClicked(UIButton Button)
{
	SelectedSquadSlot = (SelectedSquadSlot + 1) % SquadSize();
	Refresh(Button.Screen);
}

function OnOwnerClicked(UIButton Button)
{
	local XComGameState_CoopCampaign Coop;
	local int Index, Next;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop == none)
	{
		return;
	}
	Index = SelectedIndex(Button.Screen);
	Next = (Coop.OwnerOfSquadSlot(Index) + 1) % Clamp(Coop.PlayerCount, 1, class'XComGameState_CoopCampaign'.const.MAX_PLAYERS);
	if (class'CoopHostActions'.static.AssignSquadSlot(Index, Next))
	{
		Refresh(Button.Screen);
	}
}

defaultproperties
{
	ScreenClass = class'UISquadSelect';
}
