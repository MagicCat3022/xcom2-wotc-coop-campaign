//---------------------------------------------------------------------------------------
//  FILE:    CoopLineupOwner.uc
//  PURPOSE: The player of one soldier in the after-action line-up (UIAfterAction): the player's name in the player's
//           colour on a framed tab over the soldier's card, as Squad Select's owner strip draws it (CoopSlotOwner), so
//           co-op players see who plays whom. A child of the card's list item (UIAfterAction_ListItem): it stands and
//           animates in with its card. A soldier no player owns is the host's (the host plays it). Read-only on every
//           machine. The host's line-up gets its tabs from UIScreenListener_CoopLineupOwner, a guest's from
//           CoopAfterActionView (a screen listener does not fire for a subclass of its screen class).
//---------------------------------------------------------------------------------------
class CoopLineupOwner extends UIPanel;

const TAB_Y = -32;      // item-relative: over the card's top edge
const TAB_W = 186;      // Squad Select's strip
const TAB_H = 26;
const NAME_Y = -1;

var UIText NameText;
var int Slot;

// Gives each card of the line-up its tab, with the player of the card's soldier now.
static function ShowAll(UIAfterAction Lineup)
{
	local UIAfterAction_ListItem Item;
	local CoopLineupOwner Tab;
	local string Line;
	local int i;

	if (!class'CoopRole'.static.CoopActive() || Lineup.m_kSlotList == none)
	{
		return;
	}
	for (i = 0; i < Lineup.m_kSlotList.ItemCount; i++)
	{
		Item = UIAfterAction_ListItem(Lineup.m_kSlotList.GetItem(i));
		if (Item == none)
		{
			continue;
		}
		Tab = Find(Item);
		if (Tab == none)
		{
			Tab = Item.Spawn(class'CoopLineupOwner', Item).InitTab(i);
		}
		Tab.ShowOwner(OwnerOfUnit(Item.UnitReference.ObjectID));
		Line $= (Line == "" ? "" : " ") $ Item.UnitReference.ObjectID $ "=" $ Tab.Slot;
	}
	`log("line-up owners on" @ Lineup.Class.Name $ ":" @ Line,, 'CoopDebrief');
}

static function CoopLineupOwner Find(UIAfterAction_ListItem Item)
{
	local UIPanel Child;

	foreach Item.ChildPanels(Child)
	{
		if (CoopLineupOwner(Child) != none)
		{
			return CoopLineupOwner(Child);
		}
	}
	return none;
}

// The player slot of the soldier; the host's for a soldier no player owns
static function int OwnerOfUnit(int UnitID)
{
	local int OwnerSlot;

	OwnerSlot = class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)));
	return OwnerSlot == class'CoopOwnership'.const.NO_OWNER ? class'XComGameState_CoopCampaign'.const.SLOT_HOST : OwnerSlot;
}

simulated function CoopLineupOwner InitTab(int Index)
{
	InitPanel(name("CoopLineupOwner" $ Index));
	SetPosition(0, TAB_Y);
	Slot = -1;
	class'CoopPanelStyle'.static.Frame(self, name("CoopLineupBack" $ Index), 0, 0, TAB_W, TAB_H);
	NameText = Spawn(class'UIText', self);
	NameText.bAnimateOnInit = false;
	NameText.bIsNavigable = false;
	NameText.InitText(name("CoopLineupName" $ Index));
	NameText.SetPosition(0, NAME_Y);
	NameText.SetWidth(TAB_W);
	NameText.AddOnInitDelegate(OnNameInited);
	return self;
}

simulated function ShowOwner(int NewSlot)
{
	Slot = NewSlot;
	Refresh();
}

simulated function OnNameInited(UIPanel Panel)
{
	Refresh();
}

// Writes the name, once the text's clip exists.
simulated function Refresh()
{
	if (NameText.bIsInited && Slot >= 0)
	{
		NameText.SetHtmlText(class'CoopSlotOwner'.static.NameHtml(Slot, false, 0));
	}
}

defaultproperties
{
	bIsNavigable = false
	bAnimateOnInit = false
}
