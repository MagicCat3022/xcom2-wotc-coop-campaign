//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadEdit.uc
//  PURPOSE: A guest changes its own soldiers' loadouts and promotions in its own Squad Select (CoopGuestSquadSelect)
//           while the host picks the squad, without control. The frame of its loadout or promotion screen goes into the
//           guest's history as its own frame, so the change shows at once (Relays, CoopOptimism), and the change goes to
//           the host as an order, "CoopSquadEdit" (kind, player, soldier, the kind's fields, sequence). The kinds are an
//           equip (an item into a slot), a drop (the Drop Item button: the item goes back to the HQ and the slot gets
//           the best infinite item) and a promotion (an ability pick). The host queues the orders in the order they
//           arrive and applies each as its own frame (Process, BuildEdit) once it holds control and has no squad change
//           pending; it sends the batch with the frames at once, and the batch's "CoopAlign" names the orders it
//           settles (CoopSession.BatchSettles). The host's history decides: an order whose goal holds already is done
//           with no change ("CoopSquadEditDone"); an order it no longer allows (the item left the HQ inventory, the slot
//           holds another item, the soldier is not the sender's, the item is on another player's soldier in the squad)
//           is refused, and "CoopSquadEditRefused" tells the sender why and who took the item: the sender's change is
//           undone and a notice names the reason. The host sets the intro flags of an equipped armor or item in the
//           edit's frame; the frames that set them in the guest's game, Strip Gear and Reset Available Equipment are
//           dropped. A screen that changes a soldier in another way (the Armory's weapon upgrades, customization,
//           implants) is not relayed: the guest asks for control (CoopEditGate, CoopSquadLend).
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopSquadEdit extends Object config(CoopCampaign);

// what an edit changes
const EDIT_EQUIP = 0;
const EDIT_DROP = 1;
const EDIT_PROMOTE = 2;

struct SquadEdit
{
	var int FromSlot;
	var int Kind;        // EDIT_*
	var int Soldier;
	var int InvSlot;     // EInventorySlot
	var int ItemRef;     // equip: the HQ inventory item the edit takes (a stack or an infinite item gives a new item of its template); drop: the item that goes back to the HQ
	var int PrevItem;    // equip: the item the slot held, 0 for none
	var int Rank;        // promotion: the ability's place in the soldier's ability tree
	var int Branch;
	var int Cost;        // promotion: the ability points the pick costs
	var int Seq;
};

// why the host refused an edit
const REFUSE_NOT_OWNER = 1;       // the soldier is not the sender's, or not in the squad
const REFUSE_ITEM_GONE = 2;       // the item left the HQ inventory before the edit's turn
const REFUSE_SLOT_CHANGED = 3;    // the slot no longer holds the item the edit replaces or drops
const REFUSE_CANNOT_EQUIP = 4;    // the soldier cannot carry the item there
const REFUSE_CLOSED = 5;          // the host's Squad Select closed before the edit's turn
const REFUSE_ITEM_ON_OTHER = 6;   // the item to drop is on another player's soldier in the squad
const REFUSE_CANNOT_PROMOTE = 7;  // the ability is picked already, out of reach or too dear
const REFUSE_CANNOT_DROP = 8;     // the soldier cannot give the item up

// what the strategy ruleset does with a guest's frame (Classify)
const FRAME_PASS = 0;     // it is not the Squad Select view's: the ruleset goes on
const FRAME_RELAY = 1;    // it goes to the host as an edit
const FRAME_DROP = 2;     // it stays out of the history

// what the host's queue does (QueueAction)
const QUEUE_WAIT = 0;
const QUEUE_APPLY = 1;
const QUEUE_REFUSE = 2;

// the guest's newest order (@waitsquadedit)
const SENT_NONE = 0;
const SENT_WAITING = 1;
const SENT_LANDED = 2;
const SENT_REFUSED = 3;

var config bool bInited;
var config array<SquadEdit> Queue;    // host: the orders to apply, in arrival order
var config int Applied;               // host: orders applied or done since the game started (@waitsquadedit)
var config int RefusedCount;
var config bool bHold;                // host, lab: the queue keeps its orders (@holdsquadedits)
var config bool bRefuseNext;          // host, lab: the next order off the queue is refused (@refuseedit)
var config int NextSeq;               // guest
var config SquadEdit Sent;
var config int SentState;

var localized string m_strLoadoutTitle, m_strPromotionTitle, m_strNotOwner, m_strItemGone, m_strSlotChanged, m_strCannotEquip,
	m_strClosed, m_strItemOnOther, m_strCannotPromote, m_strCannotDrop, m_strItemTakenBy;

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

// The screens whose changes the edits carry: the loadout and the promotion (and the Resistance hero's). Every other
// edit screen opened above the guest's Squad Select asks for control.
static function bool RelaysScreen(UIScreen Screen)
{
	return UIArmory_Loadout(Screen) != none || UIArmory_Promotion(Screen) != none;
}

// CoopStrategyRuleset, without control: what happens to the frames (Classify). A relayed frame goes to the host as an
// order (Order). A dropped frame is gone. FRAME_PASS: the ruleset goes on.
static function int Relays(const out array<XComGameState> NewStates)
{
	local SquadEdit Edit;
	local int Action;

	if (!Relaying())
	{
		return FRAME_PASS;
	}
	Action = Classify(NewStates, Edit);
	return Action == FRAME_RELAY ? Order(Edit) : Action;
}

// Guest: a click's edit goes to the host as an order. FRAME_RELAY: its frame goes into the history as the guest's own
// frame (CoopOptimism.Clicked); FRAME_DROP while a host batch is on its way: the frame stays out, and its change shows
// after the batch.
static function int Order(out SquadEdit Edit)
{
	Send(Edit);
	return class'CoopOptimism'.static.Clicked(Edit) ? FRAME_RELAY : FRAME_DROP;
}

// What a guest's frame is while its Squad Select view is open. The frames of the relayed screens are read as edits
// (ReadEquip, ReadDrop, ReadPromotion); the frames that set the intro flags (the host's edit frame does) and the strip
// frames (never a guest's) are dropped; any other frame that changes a soldier, an item, XComHQ or a mission stays out
// of the history, as those are the host's Squad Select's.
static function int Classify(const out array<XComGameState> NewStates, out SquadEdit Edit)
{
	local XComGameState NewState;
	local XComGameStateContext_ChangeContainer Context;
	local string Info;
	local bool bRead;

	if (NewStates.Length == 1)
	{
		Context = XComGameStateContext_ChangeContainer(NewStates[0].GetContext());
		Info = Context != none ? Context.ChangeInfo : "";
		if (Info == "Equip Item" || Info == "Drop Item From Unit Loadout" || Info == "Soldier Promotion"
			|| Info == "Resistance Hero Promotion")
		{
			if (Info == "Equip Item")
			{
				bRead = ReadEquip(NewStates[0], Edit);
			}
			else if (Info == "Drop Item From Unit Loadout")
			{
				bRead = ReadDrop(NewStates[0], Edit);
			}
			else
			{
				bRead = ReadPromotion(NewStates[0], Edit);
			}
			if (bRead)
			{
				return FRAME_RELAY;
			}
			`log("squad edit: a" @ Info @ "frame that changes nothing, dropped",, 'CoopSquad');
			return FRAME_DROP;
		}
		if (Info == "Update Played Armor Intro List" || Info == "Update Equip Item Intro List")
		{
			`log("squad edit: dropped frame" @ Info $ ": the host sets it in the edit's frame",, 'CoopSquad');
			return FRAME_DROP;
		}
		if (Left(Info, 10) == "Strip Gear" || Info == "Reset Available Equipment")
		{
			`log("squad edit: dropped frame" @ Info $ ": a guest never strips gear",, 'CoopSquad');
			return FRAME_DROP;
		}
	}
	foreach NewStates(NewState)
	{
		if (TouchesSquad(NewState))
		{
			Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
			`log("squad edit: dropped frame" @ (Context != none ? Context.ChangeInfo : string(NewState.GetContext().Class.Name))
				$ ": the guest's Squad Select does not send it",, 'CoopSquad');
			return FRAME_DROP;
		}
	}
	return FRAME_PASS;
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
	Edit.Kind = EDIT_EQUIP;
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

// The edit in a pending "Drop Item From Unit Loadout" frame (UIArmory_LoadoutItem.OnDropItemClicked): the item that left
// the soldier's inventory and the slot it was in. The frame puts the item into the HQ inventory, which may merge it into
// a stack and take its state out of the frame, so the item is read from the soldier's inventory, not from the frame's
// items. The slot's replacement (the best infinite item) is a new item: the host makes its own. False when no item left.
static function bool ReadDrop(XComGameState NewState, out SquadEdit Edit)
{
	local XComGameState_Unit Unit, OldUnit;
	local XComGameState_Item Item, Before;
	local StateObjectReference Ref;
	local int First;

	foreach NewState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		break;
	}
	OldUnit = Unit != none ? XComGameState_Unit(Unit.GetPreviousVersion()) : none;
	if (OldUnit == none)
	{
		return false;
	}
	foreach OldUnit.InventoryItems(Ref)
	{
		if (Unit.InventoryItems.Find('ObjectID', Ref.ObjectID) != INDEX_NONE)
		{
			continue;
		}
		First = First == 0 ? Ref.ObjectID : First;
		Item = XComGameState_Item(NewState.GetGameStateForObjectID(Ref.ObjectID));
		if (Item != none && Item.OwnerStateObject.ObjectID == 0)
		{
			First = Ref.ObjectID;
			break;
		}
	}
	if (First == 0)
	{
		return false;
	}
	Before = VersionBefore(NewState, First);
	Edit.Kind = EDIT_DROP;
	Edit.Soldier = Unit.ObjectID;
	Edit.ItemRef = First;
	if (Before == none)
	{
		return false;
	}
	Edit.InvSlot = Before.InventorySlot;
	return true;
}

// The edit in a pending "Soldier Promotion" or "Resistance Hero Promotion" frame (UIArmory_Promotion.ComfirmAbilityCallback):
// the ability that came into the soldier's picks, and the ability points it cost (the soldier's, and the shared ones in
// the frame's AbilityPoint item). False when no ability came in.
static function bool ReadPromotion(XComGameState NewState, out SquadEdit Edit)
{
	local XComGameState_Unit Unit, OldUnit;
	local XComGameState_Item Item, OldItem;
	local SCATProgression Pick;
	local bool bFound;

	foreach NewState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		break;
	}
	OldUnit = Unit != none ? XComGameState_Unit(Unit.GetPreviousVersion()) : none;
	if (OldUnit == none)
	{
		return false;
	}
	foreach Unit.m_SoldierProgressionAbilties(Pick)
	{
		if (!Picked(OldUnit, Pick.iRank, Pick.iBranch))
		{
			Edit.Rank = Pick.iRank;
			Edit.Branch = Pick.iBranch;
			bFound = true;
			break;
		}
	}
	if (!bFound)
	{
		return false;
	}
	Edit.Kind = EDIT_PROMOTE;
	Edit.Soldier = Unit.ObjectID;
	Edit.Cost = OldUnit.AbilityPoints - Unit.AbilityPoints;
	foreach NewState.IterateByClassType(class'XComGameState_Item', Item)
	{
		OldItem = XComGameState_Item(Item.GetPreviousVersion());
		if (OldItem != none && Item.GetMyTemplateName() == 'AbilityPoint')
		{
			Edit.Cost += OldItem.Quantity - Item.Quantity;
		}
	}
	return true;
}

static function bool Picked(XComGameState_Unit Unit, int Rank, int Branch)
{
	local SCATProgression Pick;

	foreach Unit.m_SoldierProgressionAbilties(Pick)
	{
		if (Pick.iRank == Rank && Pick.iBranch == Branch)
		{
			return true;
		}
	}
	return false;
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

// The edit as the command's parameters, and back: the same order
static function Encode(SquadEdit Edit, out array<byte> Params)
{
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Kind, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Soldier, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.InvSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.ItemRef, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.PrevItem, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Rank, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Branch, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Cost, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Seq, Params);
}

static function Decode(array<byte> RawParams, out SquadEdit Edit)
{
	Edit.FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Kind = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Soldier = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.InvSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.ItemRef = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.PrevItem = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Rank = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Branch = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Cost = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Edit.Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
}

static function Send(out SquadEdit Edit)
{
	local XComGameState_Item Item;
	local array<byte> Params;
	local name Template;

	default.NextSeq = default.NextSeq + 1;
	Edit.FromSlot = class'CoopRole'.static.LocalSlot();
	Edit.Seq = default.NextSeq;
	Encode(Edit, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadEdit", Params);
	default.Sent = Edit;
	default.SentState = SENT_WAITING;
	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Edit.ItemRef));
	if (Item != none && Edit.Kind == EDIT_EQUIP)
	{
		Template = Item.GetMyTemplateName();
	}
	`log("squad edit sent:" @ Describe(Edit) @ "template=" $ Template,, 'CoopSquad');
}

static function string KindName(int Kind)
{
	return Kind == EDIT_DROP ? "drop" : (Kind == EDIT_PROMOTE ? "promote" : "equip");
}

static function string Describe(SquadEdit Edit)
{
	return "player" @ Edit.FromSlot @ "seq" @ Edit.Seq @ "soldier" @ Edit.Soldier @ "slot"
		@ GetEnum(enum'EInventorySlot', Edit.InvSlot) @ "item" @ Edit.ItemRef @ "replaces" @ Edit.PrevItem
		@ "kind=" $ KindName(Edit.Kind) @ "rank" @ Edit.Rank @ "branch" @ Edit.Branch @ "cost" @ Edit.Cost;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local SquadEdit Edit;
	local int ToSlot, Why, Who, Frame;

	if (Command == "CoopSquadEdit" && class'CoopRole'.static.IsHost())
	{
		Decode(RawParams, Edit);
		// a command carries no connection: an order still on its way from a guest that left is not the guest's any more
		if (!class'CoopRole'.static.LiveGuest(Edit.FromSlot))
		{
			`log("squad edit ignored:" @ Describe(Edit) $ ": player" @ Edit.FromSlot @ "is not a connected guest",, 'CoopSquad');
			return;
		}
		`log("squad edit received:" @ Describe(Edit) @ "queued=" $ default.Queue.Length,, 'CoopSquad');
		default.Queue.AddItem(Edit);
		Process();
	}
	else if (Command == "CoopSquadEditRefused" && !class'CoopRole'.static.IsHost())
	{
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Why = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Who = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Frame = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (ToSlot == class'CoopRole'.static.LocalSlot())
		{
			Refused(Edit.Seq, Why, Who, Frame);
		}
	}
	else if (Command == "CoopSquadEditDone" && !class'CoopRole'.static.IsHost())
	{
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Edit.Seq = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Frame = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (ToSlot == class'CoopRole'.static.LocalSlot())
		{
			Done(Edit.Seq, Frame);
		}
	}
}

// What the host does with its queue: the edits are refused when Squad Select is gone; they wait while the host's
// control is lent (the guest that holds it changes the same soldiers) or Squad Select's own squad change is pending
// (its copy of XComHQ would overwrite the edit's); otherwise they apply.
static function int QueueAction(bool bOpen, bool bControl, bool bPending)
{
	if (!bOpen)
	{
		return QUEUE_REFUSE;
	}
	if (bControl && !bPending)
	{
		return QUEUE_APPLY;
	}
	return QUEUE_WAIT;
}

// Host: the queued orders go into the history in arrival order, one frame each (ApplyQueue). CoopLink.Tick tries again
// while they wait. CoopSession.GrantBaton calls it before control goes to another player.
static function Process()
{
	local UISquadSelect Squad;
	local SquadEdit Edit;
	local array<int> Soldiers;
	local int Action;

	if (default.Queue.Length == 0)
	{
		return;
	}
	Squad = `SCREENSTACK != none ? UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect')) : none;
	Action = QueueAction(Squad != none && !Squad.bLaunched, class'CoopSession'.default.bHasBaton,
		Squad != none && Squad.UpdateState != none);
	if (Action == QUEUE_REFUSE)
	{
		foreach default.Queue(Edit)
		{
			Refuse(Edit, REFUSE_CLOSED, -1);
		}
		default.Queue.Length = 0;
		return;
	}
	if (Action == QUEUE_WAIT || default.bHold)
	{
		return;
	}
	ApplyQueue(Soldiers);
	if (Soldiers.Length > 0)
	{
		RedrawSquad(Squad);
		RefreshSoldierScreens(Soldiers);
		`log("squad select redrawn after the edits of" @ Soldiers.Length @ "soldier(s)",, 'CoopSquad');
	}
}

// Host: the first queued order comes off the queue. Its frame; none when the order's goal holds already (the sender
// has its "no change" answer) or the history no longer allows it (the sender has its refusal).
static function XComGameState NextFrame(out SquadEdit Edit)
{
	local XComGameState NewState;
	local int Why, Who;

	Edit = default.Queue[0];
	default.Queue.Remove(0, 1);
	if (default.bRefuseNext)
	{
		default.bRefuseNext = false;
		Refuse(Edit, REFUSE_ITEM_GONE, -1);
		return none;
	}
	if (GoalHolds(Edit))
	{
		NoChange(Edit);
		return none;
	}
	Who = -1;
	NewState = BuildEdit(Edit, Why, Who);
	if (NewState == none)
	{
		Refuse(Edit, Why, Who);
	}
	return NewState;
}

// Host: the queue's orders in the order they arrived. Soldiers are the units the applied frames changed. The batch with
// the frames goes out at once: the senders' changes are settled one round trip after the click.
static function ApplyQueue(out array<int> Soldiers)
{
	local SquadEdit Edit;
	local XComGameState NewState;
	local XComGameState_Unit Unit;
	local bool bApplied;

	while (default.Queue.Length > 0)
	{
		NewState = NextFrame(Edit);
		if (NewState == none)
		{
			continue;
		}
		foreach NewState.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (Soldiers.Find(Unit.ObjectID) == INDEX_NONE)
			{
				Soldiers.AddItem(Unit.ObjectID);
			}
		}
		`XCOMGAME.GameRuleset.SubmitGameState(NewState);
		Settle(Edit);
		bApplied = true;
	}
	if (bApplied)
	{
		class'CoopSession'.static.FlushBatch();
	}
}

// Host: Edit's frame is in the history. The next batch settles it: its "CoopAlign" names the order (player, sequence).
static function Settle(SquadEdit Edit)
{
	default.Applied = default.Applied + 1;
	class'CoopSession'.default.BatchSettles.AddItem(Edit.FromSlot);
	class'CoopSession'.default.BatchSettles.AddItem(Edit.Seq);
	`log("squad edit applied:" @ Describe(Edit) @ "frame" @ `XCOMHISTORY.GetCurrentHistoryIndex()
		@ "now=" $ HeldTemplate(Edit.Soldier, Edit.InvSlot),, 'CoopSquad');
}

// Host: what the order wants holds already in the history (another player, or the host, made the same change): an
// equip's item is on the soldier in the slot, or the slot no longer holds the item it replaced and holds an item of the
// same kind; a drop's item is on no soldier; a promotion's ability is picked.
static function bool GoalHolds(SquadEdit Edit)
{
	local XComGameState_Unit Unit;
	local XComGameState_Item Item, PrevItem;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Edit.Soldier));
	if (Unit == none)
	{
		return false;
	}
	if (Edit.Kind == EDIT_PROMOTE)
	{
		return Picked(Unit, Edit.Rank, Edit.Branch);
	}
	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Edit.ItemRef));
	if (Edit.Kind == EDIT_DROP)
	{
		return Item == none || Item.OwnerStateObject.ObjectID == 0;
	}
	if (Item == none)
	{
		return false;
	}
	if (Item.OwnerStateObject.ObjectID == Edit.Soldier && int(Item.InventorySlot) == Edit.InvSlot)
	{
		return true;
	}
	if (Edit.PrevItem == 0)
	{
		return false;    // a slot that held nothing: a utility slot may hold that kind of item already
	}
	PrevItem = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Edit.PrevItem));
	if (PrevItem != none && PrevItem.OwnerStateObject.ObjectID == Edit.Soldier && int(PrevItem.InventorySlot) == Edit.InvSlot)
	{
		return false;
	}
	return InStr("," $ HeldTemplate(Edit.Soldier, Edit.InvSlot) $ ",", "," $ Item.GetMyTemplateName() $ ",") != INDEX_NONE;
}

// Host: the newest batch frame a guest needs to see what the host's answer saw. The frame of the batch sent last when
// every change went out; else the current frame, which the batch with the waiting changes comes after.
static function int AnswerFrame()
{
	if (class'CoopSession'.default.BatchObjects.Length > 0)
	{
		return `XCOMHISTORY.GetCurrentHistoryIndex();
	}
	return class'CoopSession'.default.LastBatchFrame;
}

// Host: the order's goal held already: "CoopSquadEditDone" (player, sequence, frame) tells the sender, which keeps its
// change with no notice
static function NoChange(SquadEdit Edit)
{
	local array<byte> Params;
	local int Frame;

	default.Applied = default.Applied + 1;
	Frame = AnswerFrame();
	`log("squad edit done:" @ Describe(Edit) $ ": its goal holds already, no change; frame=" $ Frame,, 'CoopSquad');
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Seq, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Frame, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadEditDone", Params);
}

// The loadout and promotion screens open on a soldier of Soldiers (every one with bAll) draw the history again
static function RefreshSoldierScreens(array<int> Soldiers, optional bool bAll)
{
	local UIScreenStack Stack;
	local UIArmory Armory;
	local int i;

	Stack = `SCREENSTACK;
	if (Stack == none)
	{
		return;
	}
	for (i = 0; i < Stack.Screens.Length; i++)
	{
		Armory = UIArmory(Stack.Screens[i]);
		if (Armory == none || (!bAll && Soldiers.Find(Armory.GetUnitRef().ObjectID) == INDEX_NONE))
		{
			continue;
		}
		if (UIArmory_Loadout(Armory) != none)
		{
			UIArmory_Loadout(Armory).UpdateData(true);
		}
		else if (UIArmory_Promotion(Armory) != none)
		{
			Armory.Header.PopulateData();
			UIArmory_Promotion(Armory).PopulateData();
		}
	}
}

// Host: "CoopSquadEditRefused" (player, sequence, reason, the player who took the thing or -1, frame) goes to every guest;
// only the sender acts on it
static function Refuse(SquadEdit Edit, int Why, int Who)
{
	local array<byte> Params;
	local int Frame;

	default.RefusedCount = default.RefusedCount + 1;
	Frame = AnswerFrame();
	`log("squad edit refused:" @ Describe(Edit) @ "why=" $ Why @ "who=" $ Who @ "frame=" $ Frame,, 'CoopSquad');
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Edit.Seq, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Why, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Who, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Frame, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopSquadEditRefused", Params);
}

// The frame of Edit on the history, as the guest's screen makes it; none, with Why (REFUSE_*), when the history no
// longer allows the edit. Who: the player whose soldier holds the item an equip wanted, when it left the HQ for one.
// The host applies an order with it, and a guest applies its own orders again with it (CoopOptimism.Reapply).
static function XComGameState BuildEdit(SquadEdit Edit, out int Why, optional out int Who)
{
	Who = -1;
	if (Edit.Kind == EDIT_DROP)
	{
		return BuildDrop(Edit, Why);
	}
	if (Edit.Kind == EDIT_PROMOTE)
	{
		return BuildPromote(Edit, Why);
	}
	return BuildEquip(Edit, Why, Who);
}

// The frame of an equip, as UIArmory_Loadout.EquipItem makes it, on the frame's own XComHQ. The frame also holds the
// intro flags of an armor or item that has an equip narrative (MarkIntro).
static function XComGameState BuildEquip(SquadEdit Edit, out int Why, optional out int Who)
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

	Who = -1;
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
		Who = InvItem != none ? HolderOf(InvItem) : -1;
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
	MarkIntro(XComHQ, Unit, NewItem.GetMyTemplate());
	Why = 0;
	return NewState;
}

// The intro flags UIArmory_Loadout.EquipItem sets once an item with an equip narrative is on the soldier, set in the
// equip's own frame: the game plays the narrative on the screen that equipped it, and the flag keeps it from playing
// twice.
static function MarkIntro(XComGameState_HeadquartersXCom XComHQ, XComGameState_Unit Unit, X2ItemTemplate Template)
{
	local X2EquipmentTemplate Equipment;
	local XComNarrativeMoment Moment;

	Equipment = X2EquipmentTemplate(Template);
	if (Equipment == none || Equipment.EquipNarrative == "")
	{
		return;
	}
	Moment = XComNarrativeMoment(`CONTENT.RequestGameArchetype(Equipment.EquipNarrative));
	if (Moment != none)
	{
		MarkMoment(XComHQ, Moment, Template.ItemCat == 'armor', Unit.IsResistanceHero());
	}
}

// An armor's intro counts for soldiers that are not Resistance heroes
static function MarkMoment(XComGameState_HeadquartersXCom XComHQ, XComNarrativeMoment Moment, bool bArmor, bool bHero)
{
	if (bArmor)
	{
		if (XComHQ.CanPlayArmorIntroNarrativeMoment(Moment) && !bHero)
		{
			XComHQ.UpdatePlayedArmorIntroNarrativeMoments(Moment);
		}
	}
	else if (XComHQ.CanPlayEquipItemNarrativeMoment(Moment))
	{
		XComHQ.UpdateEquipItemNarrativeMoments(Moment);
	}
}

// The frame of a drop, as UIArmory_LoadoutItem.OnDropItemClicked makes it: the item leaves its owner for the HQ
// inventory, and the slot gets the best infinite item. The item's owner is the soldier it is on in the history: that
// soldier is the sender's, or not in the squad (nobody else's loadout changes).
static function XComGameState BuildDrop(SquadEdit Edit, out int Why)
{
	local XComGameStateHistory History;
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Sender, Owner;
	local XComGameState_Item Item, Replacement;
	local array<X2EquipmentTemplate> Best;
	local EInventorySlot Slot;
	local int OwnerID;

	History = `XCOMHISTORY;
	Slot = EInventorySlot(Edit.InvSlot);
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Sender = XComGameState_Unit(History.GetGameStateForObjectID(Edit.Soldier));
	if (Sender == none || class'CoopOwnership'.static.OwnerOf(Sender) != Edit.FromSlot
		|| XComHQ.Squad.Find('ObjectID', Edit.Soldier) == INDEX_NONE)
	{
		Why = REFUSE_NOT_OWNER;
		return none;
	}
	Item = XComGameState_Item(History.GetGameStateForObjectID(Edit.ItemRef));
	if (Item == none)
	{
		Why = REFUSE_ITEM_GONE;
		return none;
	}
	OwnerID = Item.OwnerStateObject.ObjectID;
	Owner = XComGameState_Unit(History.GetGameStateForObjectID(OwnerID));
	if (Owner == none || Item.InventorySlot != Slot)
	{
		Why = REFUSE_SLOT_CHANGED;
		return none;
	}
	if (XComHQ.Squad.Find('ObjectID', OwnerID) != INDEX_NONE && class'CoopOwnership'.static.OwnerOf(Owner) != Edit.FromSlot)
	{
		Why = REFUSE_ITEM_ON_OTHER;
		return none;
	}
	NewState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: squad edit of player" @ Edit.FromSlot);
	XComHQ = XComGameState_HeadquartersXCom(NewState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	Item = XComGameState_Item(NewState.ModifyStateObject(class'XComGameState_Item', Item.ObjectID));
	Owner = XComGameState_Unit(NewState.ModifyStateObject(class'XComGameState_Unit', OwnerID));
	if (!Owner.RemoveItemFromInventory(Item, NewState))
	{
		History.CleanupPendingGameState(NewState);
		Why = REFUSE_CANNOT_DROP;
		return none;
	}
	XComHQ.PutItemInInventory(NewState, Item);
	Best = Owner.GetBestGearForSlot(Slot);
	Owner.UpgradeEquipment(NewState, none, Best, Slot, Replacement);
	Owner.ValidateLoadout(NewState);
	Why = 0;
	return NewState;
}

// The frame of a promotion, as UIArmory_Promotion.ComfirmAbilityCallback makes it: the sender's soldier picks the
// ability (the ability points of a Resistance hero's pick come off the soldier's, then the shared ones). A soldier need
// not be in the squad.
static function XComGameState BuildPromote(SquadEdit Edit, out int Why)
{
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Edit.Soldier));
	if (Unit == none || class'CoopOwnership'.static.OwnerOf(Unit) != Edit.FromSlot)
	{
		Why = REFUSE_NOT_OWNER;
		return none;
	}
	if (Edit.Rank < 0 || Edit.Rank >= Unit.GetRank() || Edit.Rank >= Unit.AbilityTree.Length || Edit.Branch < 0
		|| Edit.Branch >= Unit.AbilityTree[Edit.Rank].Abilities.Length || Picked(Unit, Edit.Rank, Edit.Branch)
		|| (!Unit.IsResistanceHero() && Unit.HasPurchasedPerkAtRank(Edit.Rank, 2))
		|| Unit.AbilityPoints + XComHQ.GetAbilityPoints() < Edit.Cost)
	{
		Why = REFUSE_CANNOT_PROMOTE;
		return none;
	}
	NewState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: squad edit of player" @ Edit.FromSlot);
	Unit = XComGameState_Unit(NewState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	if (!Unit.BuySoldierProgressionAbility(NewState, Edit.Rank, Edit.Branch, Edit.Cost))
	{
		`XCOMHISTORY.CleanupPendingGameState(NewState);
		Why = REFUSE_CANNOT_PROMOTE;
		return none;
	}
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

// Guest, CoopOptimism: the host settled the guest's order (its batch with the change landed), or found its goal held
// already (bDone). Ms: the time since the click.
static function Landed(SquadEdit Edit, name Template, int Ms, bool bDone)
{
	if (Edit.Seq == default.Sent.Seq)
	{
		default.SentState = SENT_LANDED;
	}
	`log("squad edit landed: seq" @ Edit.Seq @ "soldier" @ Edit.Soldier @ "kind=" $ KindName(Edit.Kind) @ "template=" $ Template
		@ Ms @ "ms after it was sent" $ (bDone ? ", no change: its goal held on the host already" : "")
		@ "now=" $ HeldTemplate(Edit.Soldier, Edit.InvSlot),, 'CoopSquad');
}

// Guest, CoopSession.OnReceiveMergeGameState: the host's batch is in the history, with the guest's unsettled orders
// on top (CoopOptimism.AfterBatch). The guest's Squad Select view and the loadout and promotion screens above it draw
// it.
static function Merged(XComGameState InGameState)
{
	local CoopGuestSquadSelect View;
	local XComGameState_Unit Unit;
	local array<int> Soldiers;

	if (class'CoopRole'.static.IsHost())
	{
		return;
	}
	View = GuestView();
	if (View == none)
	{
		return;
	}
	foreach InGameState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Soldiers.AddItem(Unit.ObjectID);
	}
	View.OnBatch(InGameState);
	RefreshSoldierScreens(Soldiers);
}

// The player whose soldier holds Item, or -1
static function int HolderOf(XComGameState_Item Item)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Item.OwnerStateObject.ObjectID));
	return Unit != none ? class'CoopOwnership'.static.OwnerOf(Unit) : -1;
}

// The notice for a refusal: "Title: body", the bottom-left notice's split (CoopAvengerFeed.SplitLine); the texts are
// whole sentences that fit its lines. An item another player took names that player (Who).
static function string RefusalText(int Why, int Kind, optional int Who = -1)
{
	local string Title, Body;

	Title = Kind == EDIT_PROMOTE ? default.m_strPromotionTitle : default.m_strLoadoutTitle;
	switch (Why)
	{
	case REFUSE_ITEM_GONE:
		Body = (Who >= 0 && Who != class'CoopRole'.static.LocalSlot())
			? Repl(default.m_strItemTakenBy, "%NAME", class'CoopRoster'.static.DisplayName(Who)) : default.m_strItemGone;
		break;
	case REFUSE_SLOT_CHANGED:
		Body = default.m_strSlotChanged;
		break;
	case REFUSE_CANNOT_EQUIP:
		Body = default.m_strCannotEquip;
		break;
	case REFUSE_CLOSED:
		Body = default.m_strClosed;
		break;
	case REFUSE_ITEM_ON_OTHER:
		Body = default.m_strItemOnOther;
		break;
	case REFUSE_CANNOT_PROMOTE:
		Body = default.m_strCannotPromote;
		break;
	case REFUSE_CANNOT_DROP:
		Body = default.m_strCannotDrop;
		break;
	default:
		Body = default.m_strNotOwner;
	}
	return Title $ ": " $ Body;
}

// Guest: the host refused order Seq (REFUSE_*); player Who took the item first (-1: not known), at the host's batch
// frame Frame. CoopOptimism undoes the change and shows the notice; an order it does not know (one made on a history a
// map change replaced) has nothing on screen, and gets the notice alone.
static function Refused(int Seq, int Why, int Who, int Frame)
{
	if (Seq == default.Sent.Seq)
	{
		default.SentState = SENT_REFUSED;
	}
	`log("squad edit refused by the host: seq" @ Seq @ "why=" $ Why @ "who=" $ Who @ "frame=" $ Frame,, 'CoopSquad');
	if (!class'CoopOptimism'.static.Refused(Seq, Why, Who, Frame))
	{
		class'CoopToastPanel'.static.ShowNow(RefusalText(Why, Seq == default.Sent.Seq ? default.Sent.Kind : EDIT_EQUIP, Who));
	}
}

// Guest: order Seq's goal held on the host already, at the host's batch frame Frame
static function Done(int Seq, int Frame)
{
	`log("squad edit done by the host: seq" @ Seq @ "frame=" $ Frame,, 'CoopSquad');
	if (!class'CoopOptimism'.static.Done(Seq, Frame) && Seq == default.Sent.Seq)
	{
		default.SentState = SENT_LANDED;
	}
}
