//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadEdit.uc
//  PURPOSE: Spike (Q88): a guest changes its own soldiers' loadouts in its own Squad Select (CoopGuestSquadSelect)
//           while the host picks the squad, without control. The guest's game submits nothing: its loadout screen's
//           "Equip Item" frame stops in the strategy ruleset (Relays), and the change goes to the host as an edit,
//           "CoopSquadEdit" (player, soldier, slot, the HQ inventory item, the item it replaces, sequence). The host
//           applies the edits in the order they arrive, each as its own frame (Process, BuildEquip), and its batches
//           bring the frames to every guest. The host's history decides: an edit it no longer allows (the item left
//           the HQ inventory, the slot holds another item, the soldier is not the sender's) is refused, and
//           "CoopSquadEditRefused" tells the sender why. The guest's screens show a change once the host's batch with
//           it arrives (Merged).
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopSquadEdit extends Object config(CoopCampaign);

struct SquadEdit
{
	var int FromSlot;
	var int Soldier;
	var int InvSlot;     // EInventorySlot
	var int ItemRef;     // the HQ inventory item the edit takes: a stack or an infinite item gives a new item of its template
	var int PrevItem;    // the item the slot held, 0 for none
	var int Seq;
};

// why the host refused an edit
const REFUSE_NOT_OWNER = 1;       // the soldier is not the sender's, or not in the squad
const REFUSE_ITEM_GONE = 2;       // the item left the HQ inventory before the edit's turn
const REFUSE_SLOT_CHANGED = 3;    // the slot no longer holds the item the edit replaces
const REFUSE_CANNOT_EQUIP = 4;    // the soldier cannot carry the item there
const REFUSE_CLOSED = 5;          // the host's Squad Select closed before the edit's turn

// the guest's newest edit
const SENT_NONE = 0;
const SENT_WAITING = 1;
const SENT_LANDED = 2;
const SENT_REFUSED = 3;

var config bool bInited;
var config array<SquadEdit> Queue;    // host: the edits to apply, in arrival order
var config int Applied;               // host: edits applied and refused since the game started (@waitsquadedit)
var config int RefusedCount;
var config int NextSeq;               // guest
var config SquadEdit Sent;
var config name SentTemplate;
var config float SentAt;
var config int SentState;

static function Init()
{
	local CoopSquadEdit Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopSquadEdit';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// CoopLink.Tick, every second
static function Tick()
{
	local CoopGuestSquadSelect View;

	if (class'CoopRole'.static.IsHost())
	{
		Process();
		return;
	}
	View = GuestView();
	if (View != none && !View.bClosing && class'CoopSquadView'.static.Current() == "")
	{
		`log("guest squad select: the host left Squad Select, closing",, 'CoopSquad');
		View.CloseScreen();
	}
}

static function CoopGuestSquadSelect GuestView()
{
	return `SCREENSTACK != none ? CoopGuestSquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'CoopGuestSquadSelect')) : none;
}

// Guest: its Squad Select view is open, and its soldiers' loadout changes go to the host as edits.
static function bool Relaying()
{
	return class'CoopRole'.static.CoopActive() && !class'CoopRole'.static.IsHost()
		&& class'CoopSession'.static.IsConnected() && !class'CoopSession'.default.bHasBaton && GuestView() != none;
}

// CoopStrategyRuleset, without control: true when the frames stop here. While the guest's Squad Select view is open, an
// "Equip Item" frame goes to the host as an edit, and any other frame that changes a soldier, an item, XComHQ or a
// mission stays out of the history: those are the host's Squad Select's.
static function bool Relays(const out array<XComGameState> NewStates)
{
	local SquadEdit Edit;
	local XComGameState NewState;
	local XComGameStateContext_ChangeContainer Context;

	if (!Relaying())
	{
		return false;
	}
	if (NewStates.Length == 1 && class'CoopStrategyRuleset'.static.HasChange(NewStates, "Equip Item"))
	{
		if (ReadEquip(NewStates[0], Edit))
		{
			Send(Edit);
		}
		else
		{
			`log("squad edit: an Equip Item frame that equips nothing, dropped",, 'CoopSquad');
		}
		return true;
	}
	foreach NewStates(NewState)
	{
		if (TouchesSquad(NewState))
		{
			Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
			`log("squad edit: dropped frame" @ (Context != none ? Context.ChangeInfo : string(NewState.GetContext().Class.Name))
				$ ": the guest's Squad Select sends only equips",, 'CoopSquad');
			return true;
		}
	}
	return false;
}

static function bool TouchesSquad(XComGameState NewState)
{
	local XComGameState_BaseObject StateObject;

	foreach NewState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (XComGameState_Unit(StateObject) != none || XComGameState_Item(StateObject) != none
			|| XComGameState_HeadquartersXCom(StateObject) != none || XComGameState_MissionSite(StateObject) != none)
		{
			return true;
		}
	}
	return false;
}

// The edit in a pending "Equip Item" frame (UIArmory_Loadout.EquipItem): the item that came into the soldier's
// inventory, the slot it went to, the item that left that slot, and the HQ inventory item it came from. False when no
// item came in (the equip failed, and the frame puts everything back).
static function bool ReadEquip(XComGameState NewState, out SquadEdit Edit)
{
	local XComGameState_Unit Unit, OldUnit;
	local XComGameState_Item NewItem, Gone;
	local StateObjectReference Ref;

	foreach NewState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		break;
	}
	OldUnit = Unit != none ? XComGameState_Unit(Unit.GetPreviousVersion()) : none;
	if (OldUnit == none)
	{
		return false;
	}
	foreach Unit.InventoryItems(Ref)
	{
		if (OldUnit.InventoryItems.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
		{
			NewItem = XComGameState_Item(NewState.GetGameStateForObjectID(Ref.ObjectID));
			break;
		}
	}
	if (NewItem == none)
	{
		return false;
	}
	Edit.Soldier = Unit.ObjectID;
	Edit.InvSlot = NewItem.InventorySlot;
	Edit.PrevItem = 0;
	foreach OldUnit.InventoryItems(Ref)
	{
		if (Unit.InventoryItems.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
		{
			Gone = VersionBefore(NewState, Ref.ObjectID);
			if (Gone != none && Gone.InventorySlot == NewItem.InventorySlot)
			{
				Edit.PrevItem = Ref.ObjectID;
				break;
			}
		}
	}
	// an item that moved out of the HQ inventory is its own inventory item; a new one came from a stack or an
	// infinite item of its template
	Edit.ItemRef = NewItem.GetPreviousVersion() != none ? NewItem.ObjectID : SourceOf(NewState, NewItem.GetMyTemplateName());
	return Edit.ItemRef > 0;
}

// Object ObjectID as it was before NewState
static function XComGameState_Item VersionBefore(XComGameState NewState, int ObjectID)
{
	local XComGameState_Item Item;

	Item = XComGameState_Item(NewState.GetGameStateForObjectID(ObjectID));
	if (Item != none)
	{
		return XComGameState_Item(Item.GetPreviousVersion());
	}
	return XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
}

// The HQ inventory item of template TemplateName that NewState took a new item from: the stack it counted down, else
// the unmodified (infinite) item of that template
static function int SourceOf(XComGameState NewState, name TemplateName)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Item;
	local StateObjectReference Ref;
	local int Infinite;

	foreach NewState.IterateByClassType(class'XComGameState_HeadquartersXCom', XComHQ)
	{
		break;
	}
	XComHQ = XComHQ != none ? XComGameState_HeadquartersXCom(XComHQ.GetPreviousVersion())
		: XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	foreach XComHQ.Inventory(Ref)
	{
		Item = VersionBefore(NewState, Ref.ObjectID);
		if (Item == none || Item.GetMyTemplateName() != TemplateName)
		{
			continue;
		}
		if (NewState.GetGameStateForObjectID(Ref.ObjectID) != none)
		{
			return Ref.ObjectID;
		}
		if (Infinite == 0 && !Item.HasBeenModified())
		{
			Infinite = Ref.ObjectID;
		}
	}
	return Infinite;
}

static function Send(out SquadEdit Edit)
{
	local XComGameState_Item Item;
	local array<byte> Params;

	default.NextSeq = default.NextSeq + 1;
	Edit.FromSlot = class'CoopRole'.static.LocalSlot();
	Edit.Seq = default.NextSeq;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Soldier, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.InvSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.ItemRef, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.PrevItem, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Seq, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadEdit", Params);
	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Edit.ItemRef));
	default.Sent = Edit;
	default.SentTemplate = Item != none ? Item.GetMyTemplateName() : '';
	default.SentAt = class'CoopSession'.static.Now();
	default.SentState = SENT_WAITING;
	`log("squad edit sent:" @ Describe(Edit) @ "template=" $ default.SentTemplate,, 'CoopSquad');
}

static function string Describe(SquadEdit Edit)
{
	return "player" @ Edit.FromSlot @ "seq" @ Edit.Seq @ "soldier" @ Edit.Soldier @ "slot"
		@ GetEnum(enum'EInventorySlot', Edit.InvSlot) @ "item" @ Edit.ItemRef @ "replaces" @ Edit.PrevItem;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local SquadEdit Edit;
	local int ToSlot, Why;

	if (Command == "CoopSquadEdit" && class'CoopRole'.static.IsHost())
	{
		Edit.FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.Soldier = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.InvSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.ItemRef = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.PrevItem = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		`log("squad edit received:" @ Describe(Edit) @ "queued=" $ default.Queue.Length,, 'CoopSquad');
		default.Queue.AddItem(Edit);
		Process();
	}
	else if (Command == "CoopSquadEditRefused" && !class'CoopRole'.static.IsHost())
	{
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Why = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (ToSlot == class'CoopRole'.static.LocalSlot())
		{
			Refused(Edit.Seq, Why);
		}
	}
}

// Host: the queued edits go into the history in arrival order, one frame each. A frame needs control, which the host
// holds in Squad Select except while it lends it (CoopSquadLend), and Squad Select's own pending squad change goes in
// first: its copy of XComHQ would overwrite the edit's. CoopLink.Tick tries again.
static function Process()
{
	local UISquadSelect Squad;
	local SquadEdit Edit;
	local XComGameState NewState;
	local int Why, Done;

	if (default.Queue.Length == 0)
	{
		return;
	}
	Squad = `SCREENSTACK != none ? UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect')) : none;
	if (Squad == none || Squad.bLaunched)
	{
		foreach default.Queue(Edit)
		{
			Refuse(Edit, REFUSE_CLOSED);
		}
		default.Queue.Length = 0;
		return;
	}
	if (!class'CoopSession'.default.bHasBaton || Squad.UpdateState != none)
	{
		return;
	}
	while (default.Queue.Length > 0)
	{
		Edit = default.Queue[0];
		default.Queue.Remove(0, 1);
		NewState = BuildEquip(Edit, Why);
		if (NewState == none)
		{
			Refuse(Edit, Why);
			continue;
		}
		`XCOMGAME.GameRuleset.SubmitGameState(NewState);
		default.Applied = default.Applied + 1;
		Done++;
		`log("squad edit applied:" @ Describe(Edit) @ "frame" @ `XCOMHISTORY.GetCurrentHistoryIndex()
			@ "now=" $ HeldTemplate(Edit.Soldier, Edit.InvSlot),, 'CoopSquad');
	}
	if (Done > 0)
	{
		RedrawSquad(Squad);
		`log("squad select redrawn after" @ Done @ "edit(s)",, 'CoopSquad');
	}
}

static function Refuse(SquadEdit Edit, int Why)
{
	local array<byte> Params;

	default.RefusedCount = default.RefusedCount + 1;
	`log("squad edit refused:" @ Describe(Edit) @ "why=" $ Why,, 'CoopSquad');
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Seq, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Why, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadEditRefused", Params);
}

// The frame of Edit on the host's history, as UIArmory_Loadout.EquipItem makes it, on the frame's own XComHQ; none, with
// Why (REFUSE_*), when the history no longer allows the edit.
static function XComGameState BuildEquip(SquadEdit Edit, out int Why)
{
	local XComGameStateHistory History;
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local XComGameState_Item InvItem, PrevItem, NewItem;
	local array<XComGameState_Item> Utility;
	local X2WeaponTemplate WeaponTemplate;
	local EInventorySlot Slot;
	local bool bAddToFront;

	History = `XCOMHISTORY;
	Slot = EInventorySlot(Edit.InvSlot);
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Unit = XComGameState_Unit(History.GetGameStateForObjectID(Edit.Soldier));
	if (Unit == none || class'CoopOwnership'.static.OwnerOf(Unit) != Edit.FromSlot
		|| XComHQ.Squad.Find('ObjectID', Edit.Soldier) == INDEX_NONE)
	{
		Why = REFUSE_NOT_OWNER;
		return none;
	}
	InvItem = XComGameState_Item(History.GetGameStateForObjectID(Edit.ItemRef));
	if (InvItem == none || XComHQ.Inventory.Find('ObjectID', Edit.ItemRef) == INDEX_NONE)
	{
		Why = REFUSE_ITEM_GONE;
		return none;
	}
	PrevItem = Edit.PrevItem > 0 ? XComGameState_Item(History.GetGameStateForObjectID(Edit.PrevItem)) : none;
	if (Edit.PrevItem > 0 && (PrevItem == none || Unit.InventoryItems.Find('ObjectID', Edit.PrevItem) == INDEX_NONE
		|| PrevItem.InventorySlot != Slot))
	{
		Why = REFUSE_SLOT_CHANGED;
		return none;
	}
	NewState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: squad edit of player" @ Edit.FromSlot);
	Unit = XComGameState_Unit(NewState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	XComHQ = XComGameState_HeadquartersXCom(NewState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	Utility = class'UIUtilities_Strategy'.static.GetEquippedUtilityItems(Unit, NewState);
	bAddToFront = Utility.Length > 0 && Utility[0].ObjectID == Edit.PrevItem;
	if (PrevItem != none)
	{
		PrevItem = XComGameState_Item(NewState.ModifyStateObject(class'XComGameState_Item', PrevItem.ObjectID));
	}
	if ((PrevItem != none && !Unit.RemoveItemFromInventory(PrevItem, NewState))
		|| !Unit.CanAddItemToInventory(InvItem.GetMyTemplate(), Slot, NewState))
	{
		History.CleanupPendingGameState(NewState);
		Why = REFUSE_CANNOT_EQUIP;
		return none;
	}
	XComHQ.GetItemFromInventory(NewState, InvItem.GetReference(), NewItem);
	NewItem = XComGameState_Item(NewState.ModifyStateObject(class'XComGameState_Item', NewItem.ObjectID));
	// an unmodified primary weapon takes the soldier's weapon colours (UIArmory_Loadout.EquipItem)
	if (!NewItem.HasBeenModified() && Slot == eInvSlot_PrimaryWeapon)
	{
		WeaponTemplate = X2WeaponTemplate(NewItem.GetMyTemplate());
		NewItem.WeaponAppearance.iWeaponTint = (WeaponTemplate != none && WeaponTemplate.bUseArmorAppearance)
			? Unit.kAppearance.iArmorTint : Unit.kAppearance.iWeaponTint;
		NewItem.WeaponAppearance.nmWeaponPattern = Unit.kAppearance.nmWeaponPattern;
	}
	if (!Unit.AddItemToInventory(NewItem, Slot, NewState, bAddToFront))
	{
		History.CleanupPendingGameState(NewState);
		Why = REFUSE_CANNOT_EQUIP;
		return none;
	}
	if (PrevItem != none)
	{
		XComHQ.PutItemInInventory(NewState, PrevItem);
	}
	Unit.ValidateLoadout(NewState);
	Why = 0;
	return NewState;
}

// The templates of the items soldier UnitID holds in slot InvSlot (EInventorySlot), joined with ","
static function string HeldTemplate(int UnitID, int InvSlot)
{
	local XComGameState_Unit Unit;
	local XComGameState_Item Item;
	local array<XComGameState_Item> Items;
	local string Out;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit == none)
	{
		return "";
	}
	Items = Unit.GetAllItemsInSlot(EInventorySlot(InvSlot));
	foreach Items(Item)
	{
		Out $= (Out != "" ? "," : "") $ Item.GetMyTemplateName();
	}
	return Out;
}

// Squad Select draws every soldier again from the history, whatever covers it (UpdateData does not depend on the focus)
static function RedrawSquad(UISquadSelect Squad)
{
	local UISquadSelect_ListItem Item;
	local int i;

	if (Squad == none || Squad.m_kSlotList == none)
	{
		return;
	}
	for (i = 0; i < Squad.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(i));
		if (Item != none)
		{
			Item.bDirty = true;
		}
	}
	Squad.bDirty = true;
	Squad.UpdateData();
}

// Guest, CoopSession.OnReceiveMergeGameState: the host's batch is in the history. The guest's Squad Select view and a
// loadout screen above it draw it; the edit the guest sent last has landed once its soldier holds the item.
static function Merged(XComGameState InGameState)
{
	local CoopGuestSquadSelect View;
	local UIArmory_Loadout Loadout;

	if (class'CoopRole'.static.IsHost())
	{
		return;
	}
	View = GuestView();
	if (View == none)
	{
		return;
	}
	View.OnBatch(InGameState);
	Loadout = UIArmory_Loadout(`SCREENSTACK.GetFirstInstanceOf(class'UIArmory_Loadout'));
	if (Loadout != none && InGameState.GetGameStateForObjectID(Loadout.GetUnitRef().ObjectID) != none)
	{
		Loadout.UpdateData(true);
	}
	if (default.SentState == SENT_WAITING
		&& InStr("," $ HeldTemplate(default.Sent.Soldier, default.Sent.InvSlot) $ ",", "," $ default.SentTemplate $ ",") != INDEX_NONE)
	{
		default.SentState = SENT_LANDED;
		`log("squad edit landed: seq" @ default.Sent.Seq @ "soldier" @ default.Sent.Soldier @ "holds" @ default.SentTemplate
			@ int((class'CoopSession'.static.Now() - default.SentAt) * 1000) @ "ms after it was sent",, 'CoopSquad');
	}
}

static function Refused(int Seq, int Why)
{
	local XComGameState_Item Item;
	local UIArmory_Loadout Loadout;
	local string ItemName, Text;

	if (Seq == default.Sent.Seq)
	{
		default.SentState = SENT_REFUSED;
	}
	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(default.Sent.ItemRef));
	ItemName = Item != none ? Item.GetMyTemplate().GetItemFriendlyName() : "the item";
	switch (Why)
	{
	case REFUSE_ITEM_GONE:
		Text = ItemName @ "is gone: another soldier took it first";
		break;
	case REFUSE_SLOT_CHANGED:
		Text = "the loadout changed first: pick again";
		break;
	case REFUSE_CANNOT_EQUIP:
		Text = "the soldier cannot carry" @ ItemName;
		break;
	case REFUSE_CLOSED:
		Text = "the host left Squad Select";
		break;
	default:
		Text = "not your soldier";
	}
	`log("squad edit refused by the host: seq" @ Seq @ "why=" $ Why,, 'CoopSquad');
	class'CoopRoster'.static.Toast("Loadout change refused:" @ Text);
	// the loadout screen took the old weapon off the soldier's pawn when it made the change the host refused
	Loadout = `SCREENSTACK != none ? UIArmory_Loadout(`SCREENSTACK.GetFirstInstanceOf(class'UIArmory_Loadout')) : none;
	if (Loadout != none)
	{
		Loadout.UpdateData(true);
	}
}
