//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadEditFixture.uc
//  PURPOSE: The campaign of the squad edit tests (CoopSquadEdit, spike Q88), on the host: a squad of three rookies in
//           Kevlar armor with a conventional rifle, Ann the host's, Bob the first guest's and Cid the second guest's,
//           and an HQ inventory with the only Chosen rifle (ChosenRifle_XCOM, quantity 1) and a magnetic rifle
//           (AssaultRifle_MG, an infinite item). The item templates are the game's: template tests (CoopTemplateTests).
//---------------------------------------------------------------------------------------
class CoopSquadEditFixture extends CoopScriptTest abstract;

const SECOND_GUEST = 2;

var XComGameState_Unit Ann, Bob, Cid;
var XComGameState_Item Rifle, Spare;

function Build()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	StartInPlay(class'XComGameState_CoopCampaign');
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_Item');
	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	Ann = AddRookie(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Ann");
	Bob = AddRookie(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST, "Bob");
	Cid = AddRookie(Frame, SECOND_GUEST, "Cid");
	XComHQ.Squad[0] = Ann.GetReference();
	XComHQ.Squad[1] = Bob.GetReference();
	XComHQ.Squad.AddItem(Cid.GetReference());
	Rifle = AddToInventory(Frame, XComHQ, 'ChosenRifle_XCOM');
	Spare = AddToInventory(Frame, XComHQ, 'AssaultRifle_MG');
	Submit(Frame);
}

// A rookie of player Owner named "<First> Lee" with armor (Armor) and a primary weapon. Its character template is a copy of the
// game's soldier template without its appearance rule: armor on a soldier picks a torso through
// XComGameInfo.SharedBodyPartFilter, which the editor lacks (the native torso pick crashes).
static function XComGameState_Unit AddRookie(XComGameState Frame, int Owner, string First, optional name Armor = 'KevlarArmor')
{
	local X2CharacterTemplate Template;
	local XComGameState_Unit Unit;

	Template = new class'X2CharacterTemplate'(class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('Soldier'));
	Template.bAppearanceDefinesPawn = false;
	Unit = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit', Template));
	class'CoopOwnership'.static.SetOwner(Unit, Owner);
	Unit.SetUnitName(First, "Lee", "");
	Unit.SetSoldierClassTemplate('Rookie');
	Equip(Frame, Unit, Armor, eInvSlot_Armor);
	Equip(Frame, Unit, 'AssaultRifle_CV', eInvSlot_PrimaryWeapon);
	return Unit;
}

static function Equip(XComGameState Frame, XComGameState_Unit Unit, name TemplateName, EInventorySlot Slot)
{
	Unit.AddItemToInventory(class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(TemplateName)
		.CreateInstanceFromTemplate(Frame), Slot, Frame);
}

static function XComGameState_Item AddToInventory(XComGameState Frame, XComGameState_HeadquartersXCom XComHQ, name TemplateName)
{
	local XComGameState_Item Item;

	Item = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(TemplateName).CreateInstanceFromTemplate(Frame);
	Item.Quantity = 1;
	XComHQ.AddItemToHQInventory(Item);
	return Item;
}

// The edit of player FromSlot: Unit's primary weapon becomes inventory item ItemID in place of item PrevID
static function CoopSquadEdit.SquadEdit PrimaryEdit(int FromSlot, XComGameState_Unit Unit, int ItemID, int PrevID)
{
	local CoopSquadEdit.SquadEdit Edit;

	Edit.FromSlot = FromSlot;
	Edit.Soldier = Unit.ObjectID;
	Edit.InvSlot = eInvSlot_PrimaryWeapon;
	Edit.ItemRef = ItemID;
	Edit.PrevItem = PrevID;
	Edit.Seq = 1;
	return Edit;
}

// The item Unit holds in its primary weapon slot now
static function int PrimaryOf(XComGameState_Unit Unit)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID)).GetItemInSlot(eInvSlot_PrimaryWeapon).ObjectID;
}

static function bool InInventory(int ItemID)
{
	return class'UIUtilities_Strategy'.static.GetXComHQ().Inventory.Find('ObjectID', ItemID) != INDEX_NONE;
}

// The pending frame UIArmory_Loadout.EquipItem makes when Unit's primary weapon becomes inventory item ItemID: the
// item comes out of the inventory of the history's XComHQ (UIArmory_Loadout.GetItemFromInventory)
static function XComGameState LoadoutEquipFrame(XComGameState_Unit Unit, int ItemID)
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item PrevItem, NewItem;
	local StateObjectReference ItemRef;

	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Equip Item");
	Unit = XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	PrevItem = XComGameState_Item(Frame.ModifyStateObject(class'XComGameState_Item', Unit.GetItemInSlot(eInvSlot_PrimaryWeapon).ObjectID));
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	Unit.RemoveItemFromInventory(PrevItem, Frame);
	ItemRef.ObjectID = ItemID;
	class'UIUtilities_Strategy'.static.GetXComHQ().GetItemFromInventory(Frame, ItemRef, NewItem);
	NewItem = XComGameState_Item(Frame.ModifyStateObject(class'XComGameState_Item', NewItem.ObjectID));
	Unit.AddItemToInventory(NewItem, eInvSlot_PrimaryWeapon, Frame);
	XComHQ.PutItemInInventory(Frame, PrevItem);
	Unit.ValidateLoadout(Frame);
	return Frame;
}

// The edit of player FromSlot: the item ItemID goes off Unit back to the HQ inventory
static function CoopSquadEdit.SquadEdit DropEdit(int FromSlot, XComGameState_Unit Unit, int ItemID)
{
	local CoopSquadEdit.SquadEdit Edit;

	Edit.FromSlot = FromSlot;
	Edit.Kind = class'CoopSquadEdit'.const.EDIT_DROP;
	Edit.Soldier = Unit.ObjectID;
	Edit.InvSlot = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(ItemID)).InventorySlot;
	Edit.ItemRef = ItemID;
	Edit.Seq = 1;
	return Edit;
}

// The edit of player FromSlot: Unit picks the ability of rank Rank and branch Branch for Cost ability points
static function CoopSquadEdit.SquadEdit PromoteEdit(int FromSlot, XComGameState_Unit Unit, int Rank, int Branch, int Cost)
{
	local CoopSquadEdit.SquadEdit Edit;

	Edit.FromSlot = FromSlot;
	Edit.Kind = class'CoopSquadEdit'.const.EDIT_PROMOTE;
	Edit.Soldier = Unit.ObjectID;
	Edit.Rank = Rank;
	Edit.Branch = Branch;
	Edit.Cost = Cost;
	Edit.Seq = 1;
	return Edit;
}

// The state the edit tests share between tests: no edit queued, none counted
static function ClearQueue()
{
	class'CoopSquadEdit'.default.Queue.Length = 0;
	class'CoopSquadEdit'.default.Applied = 0;
	class'CoopSquadEdit'.default.RefusedCount = 0;
	class'CoopSquadEdit'.default.bHold = false;
	class'CoopRoster'.default.Toasts.Length = 0;
}

// The pending frame UIArmory_LoadoutItem.OnDropItemClicked makes when ItemID leaves its owner: the item goes into the
// history's XComHQ inventory, and the slot gets the best infinite item
static function XComGameState LoadoutDropFrame(int ItemID)
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Item, Replacement;
	local XComGameState_Unit Owner;
	local array<X2EquipmentTemplate> Best;
	local EInventorySlot Slot;

	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Drop Item From Unit Loadout");
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	Item = XComGameState_Item(Frame.ModifyStateObject(class'XComGameState_Item', ItemID));
	Slot = Item.InventorySlot;
	Owner = XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Item.OwnerStateObject.ObjectID));
	Owner.RemoveItemFromInventory(Item, Frame);
	XComHQ.PutItemInInventory(Frame, Item);
	Best = Owner.GetBestGearForSlot(Slot);
	Owner.UpgradeEquipment(Frame, none, Best, Slot, Replacement);
	Owner.ValidateLoadout(Frame);
	return Frame;
}

// The pending frame UIArmory_Promotion.ComfirmAbilityCallback makes when Unit picks an ability
static function XComGameState PromotionFrame(XComGameState_Unit Unit, int Rank, int Branch, int Cost)
{
	local XComGameState Frame;

	Frame = `XCOMHISTORY.CreateNewGameState(true, class'XComGameStateContext_ChangeContainer'.static.CreateEmptyChangeContainer("Soldier Promotion"));
	XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID)).BuySoldierProgressionAbility(Frame, Rank, Branch, Cost);
	return Frame;
}

// Unit becomes a Corporal Ranger: it can pick the ability of rank 1 (Branch 0 or 1)
static function RankUpTwice(XComGameState_Unit Unit)
{
	local XComGameState Frame;

	Frame = NewFrame();
	Unit = XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.RankUpSoldier(Frame, 'Ranger');
	Unit.RankUpSoldier(Frame);
	Submit(Frame);
}

// A rookie of the first guest in the squad whose armor adds a utility slot: it has room for two utility items (ValidateLoadout
// sets the slot count from the armor)
static function XComGameState_Unit AddUtilityRookie()
{
	local XComGameState Frame;
	local XComGameState_Unit Unit;

	Frame = NewFrame();
	Unit = AddRookie(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST, "Dee", 'MediumPlatedArmor');
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID)).Squad.AddItem(Unit.GetReference());
	Submit(Frame);
	return Unit;
}

// The item Unit holds in slot Slot now, 0 for none
static function int HeldIn(XComGameState_Unit Unit, EInventorySlot Slot)
{
	local XComGameState_Item Item;

	Item = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID)).GetItemInSlot(Slot);
	return Item != none ? Item.ObjectID : 0;
}
