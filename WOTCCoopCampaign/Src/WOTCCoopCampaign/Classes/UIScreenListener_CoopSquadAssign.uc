//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopSquadAssign.uc
//  PURPOSE: Squad select: who plays each soldier of the squad in this mission. Every soldier's slot shows its owner
//           (CoopSlotOwner): the host's is a choice, "< ANN >", that a click or a key changes: on an empty slot at once
//           (CoopHostActions.AssignSquadSlot, one ordinary frame), on a slot with a soldier only after the game's
//           question (CoopSlotGive, CoopHostActions.HandOverSlot). A guest's shows the name. The strip is a child of the slot's list
//           item (UISquadSelect_ListItem), which holds its soldier's squad index (SlotIndex), so it stands with its
//           soldier whatever place the game gives the slot. Only once the campaign has a co-op object.
//           The host's Launch button asks first about each strip that still previews a player (HookLaunch,
//           CoopSlotOwner.PressLaunch).
//           Squad Select of robojumper's squad select mod draws its own list (m_kSlotList is hidden): no strip shows
//           there, and the Armory's owner row assigns the soldiers.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopSquadAssign extends UIScreenListener;

const REFRESH_SECONDS = 0.5;    // the list adds and moves its items on its own; a guest sees the host's changes in merges

event OnInit(UIScreen Screen)
{
	if (!class'CoopRole'.static.CoopActive() || UISquadSelect(Screen) == none)
	{
		return;
	}
	Screen.SetTimer(REFRESH_SECONDS, true, nameof(RefreshStrips), self);
	RefreshStrips();
}

event OnReceiveFocus(UIScreen Screen)
{
	if (class'CoopRole'.static.CoopActive() && UISquadSelect(Screen) != none)
	{
		RefreshStrips();
	}
}

function RefreshStrips()
{
	local UISquadSelect Screen;

	Screen = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	if (Screen != none)
	{
		ShowStrips(Screen);
		HookLaunch(Screen);
	}
}

// The host's button under the last card goes through CoopSlotOwner.PressLaunch where the strips show (the game's list).
// The game makes the button again at each squad change of a mission of two squads
// (UISquadSelect.CreateOrUpdateLaunchButton: OnNextSquad, then OnLaunchMission), and the next refresh takes it again; a
// button another mod took stays that mod's. The comparisons go through delegates: "Button.OnClickedDelegate ==
// Screen.OnLaunchMission" reads false for the button the game made (script test LaunchButtonAsksFirst).
function HookLaunch(UISquadSelect Screen)
{
	local delegate<UIButton.OnClickedDelegate> Launch, NextSquad;
	local UIButton Button;

	Button = Screen.LaunchButton;
	if (Button == none || !class'CoopRole'.static.IsHost() || Screen.m_kSlotList == none || !Screen.m_kSlotList.bIsVisible)
	{
		return;
	}
	Launch = Screen.OnLaunchMission;
	NextSquad = Screen.OnNextSquad;
	if (Button.OnClickedDelegate == Launch || Button.OnClickedDelegate == NextSquad)
	{
		Button.OnClickedDelegate = LaunchClicked;
	}
}

function LaunchClicked(UIButton Button)
{
	class'CoopSlotOwner'.static.PressLaunch(UISquadSelect(Button.Screen));
}

static function int SquadSize()
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return Max(1, Max((Coop != none) ? Coop.SquadSlotOwner.Length : 0, `XCOMHQ.Squad.Length));
}

// Gives each slot the screen shows a strip with its owner and hides the strips of the others.
static function ShowStrips(UISquadSelect Screen)
{
	local UISquadSelect_ListItem Item;
	local CoopSlotOwner Strip;
	local array<UISquadSelect_ListItem> Shown;
	local int i;

	Shown = ShownItems(Screen, SquadSize());
	for (i = 0; Screen.m_kSlotList != none && i < Screen.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(Screen.m_kSlotList.GetItem(i));
		if (Item == none || !Item.bIsInited)
		{
			continue;
		}
		Strip = FindStrip(Item);
		if (Shown.Find(Item) == INDEX_NONE)
		{
			if (Strip != none)
			{
				Strip.Hide();
			}
			continue;
		}
		if (Strip != none && Strip.SquadIndex != Item.SlotIndex)
		{
			Strip.Remove();
			Strip = none;
		}
		if (Strip == none)
		{
			Strip = Item.Spawn(class'CoopSlotOwner', Item).InitStrip(Item.SlotIndex);
		}
		Strip.Show();
		Strip.Refresh();
	}
}

// The strip of a list item, or none.
static function CoopSlotOwner FindStrip(UISquadSelect_ListItem Item)
{
	local UIPanel Child;

	foreach Item.ChildPanels(Child)
	{
		if (CoopSlotOwner(Child) != none)
		{
			return CoopSlotOwner(Child);
		}
	}
	return none;
}

// The slot list's items that stand on the screen as a soldier's slot, left to right, each squad index once. Without
// the game's list on screen (robojumper's draws its own): none.
static function array<UISquadSelect_ListItem> ShownItems(UISquadSelect Screen, int Size)
{
	local UISquadSelect_ListItem Item;
	local array<UISquadSelect_ListItem> Items;
	local array<int> Seen;
	local int i;

	if (Screen == none || Screen.m_kSlotList == none || !Screen.m_kSlotList.bIsVisible)
	{
		return Items;
	}
	for (i = 0; i < Screen.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(Screen.m_kSlotList.GetItem(i));
		if (Item != none && IsSlot(Item.SlotIndex, Item.bIsVisible, Item.bDisabled, Size, Seen))
		{
			Seen.AddItem(Item.SlotIndex);
			Items.AddItem(Item);
		}
	}
	return Items;
}

// True when a list item stands on the screen as a soldier's slot: not a hidden item, nor a disabled one
// (UISquadSelect.UpdateData disables an extra slot the player has not unlocked and hides one that only keeps the list
// aligned), and its squad index inside the squad and not yet shown (a spare item keeps the index 0).
static function bool IsSlot(int SlotIndex, bool bVisible, bool bDisabled, int Size, array<int> Seen)
{
	return bVisible && !bDisabled && SlotIndex >= 0 && SlotIndex < Size && Seen.Find(SlotIndex) == INDEX_NONE;
}

// The squad indices of Squad Select's soldiers left to right on the screen, then the squad's other indices below
// Size (the squad's order when the screen shows none). The game stands its soldiers in UISquadSelect.SlotListOrder
// (squad indices 4, 1, 0, 2, 3, 5; 1, 0, 2, 3 for four: the first two in the middle).
static function array<int> ShownOrder(UISquadSelect Screen, int Size)
{
	local array<UISquadSelect_ListItem> Items;
	local array<int> Shown;
	local int i;

	Items = ShownItems(Screen, Size);
	for (i = 0; i < Items.Length; i++)
	{
		Shown.AddItem(Items[i].SlotIndex);
	}
	return SlotOrder(Shown, Size);
}

// Shown (squad indices in their order on the screen) then every other index below Size in its order.
static function array<int> SlotOrder(array<int> Shown, int Size)
{
	local array<int> Order;
	local int Index;

	Order = Shown;
	for (Index = 0; Index < Size; Index++)
	{
		if (Order.Find(Index) == INDEX_NONE)
		{
			Order.AddItem(Index);
		}
	}
	return Order;
}

// The strip of the slot the host's cursor is on, or none: the slot list's selected item.
static function CoopSlotOwner FocusedStrip(UISquadSelect Screen)
{
	local UISquadSelect_ListItem Item;
	local CoopSlotOwner Strip;

	if (Screen == none || Screen.m_kSlotList == none || !Screen.m_kSlotList.bIsVisible)
	{
		return none;
	}
	Item = UISquadSelect_ListItem(Screen.m_kSlotList.GetItem(Screen.m_kSlotList.SelectedIndex));
	Strip = Item != none ? FindStrip(Item) : none;
	return (Strip != none && Strip.bIsVisible) ? Strip : none;
}

defaultproperties
{
	ScreenClass = class'UISquadSelect';
}
