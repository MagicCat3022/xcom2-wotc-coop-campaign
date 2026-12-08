//---------------------------------------------------------------------------------------
//  FILE:    CoopOptimism.uc
//  PURPOSE: A guest's own Squad Select edits show at once (edit authority design v2, stage 1). The guest's click runs the
//           game's own code, and its frame goes into the guest's history as the guest's own frame (Clicked); the order
//           goes to the host (CoopSquadEdit.Send). The host settles the order in a batch, finds its goal true already
//           ("CoopSquadEditDone"), or refuses it when another player took the same thing first ("CoopSquadEditRefused").
//           The guest's own frames never sit under the host's data. Before each host batch lands ("CoopAlign",
//           BeforeBatch) the guest takes them out of its history (ObliterateGameStatesFromHistory), so the batch lands on
//           the host's exact state and the fingerprints compare that state. After it (AfterBatch) the guest applies its
//           unsettled orders again on top, with the builder the host uses (CoopSquadEdit.BuildEdit).
//           An undo happens only on a real race: an order that no longer applies on the host's newer state, or that the
//           host refused. The screens draw the history again, the game's negative sound plays once, and one notice names
//           who took the thing first; the notice comes with the host's refusal, at once (CoopToastPanel.ShowNow: over the
//           guest's Squad Select in the box at the top). An order whose goal is true already ends with no undo, no sound
//           and no notice.
//           A click while a host batch is on its way (between its "CoopAlign" and its merge: the gap) puts no frame in:
//           its frame would sit under the merge. Its order goes to the host, and its change shows once the batch landed.
//           A new map forgets the orders (Reset): the history they were made on is gone.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopOptimism extends Object config(CoopCampaign) dependson(CoopSquadEdit);

// what an order of the guest's is (OwnOrder.State)
const ORDER_SHOWN = 0;      // its frame is in the history, above OwnFrom
const ORDER_GAP = 1;        // clicked in the gap: no frame yet; it is applied after the batch (AfterBatch)
const ORDER_HIDDEN = 2;     // applying it again failed: it is undone on screen, and the host's refusal brings the notice
const ORDER_REFUSED = 3;    // refused before this machine had the host's batch that took the thing: undone when it lands
const ORDER_DONE = 4;       // its goal holds on the host already: it goes with no undo when the host's batch lands

struct OwnOrder
{
	var CoopSquadEdit.SquadEdit Edit;
	var name Template;      // equip: the template of the item it takes
	var int State;          // ORDER_*
	var float ClickedAt;    // RealNow at the click: the time of the click's engine frame
	var bool bDrawn;        // its screens were checked (CheckShown)
	var int Why;            // refused: CoopSquadEdit.REFUSE_*
	var int Who;            // refused: the player who took the thing first; -1 when not known
	var int HostFrame;      // refused or done: the host's newest batch frame when it answered
};

// A check that an order's change was on the screens; its log waits for a later engine frame (CheckDrawn)
struct DrawnCheck
{
	var string What;        // the order (Label)
	var float ClickedAt;
	var float CheckedAt;    // RealNow at the check
	var int Frames;         // engine frames from the click's frame to the checked frame, both counted
};

var config array<OwnOrder> Pending;     // the guest's orders the host has not settled, in the order they were clicked
var config int OwnFrom;                 // the history index of the guest's first own frame; 0 when it has none
var config bool bGapOpen;               // a host batch is announced and has not landed yet
var config array<int> Settles;          // the announced batch's settled orders: player and sequence, in pairs
var config bool bReapplying;            // CoopStrategyRuleset lets the frame of an order applied again in
var config array<int> KeySoldiers;      // the soldiers of the pending orders and what they held before a rollback
var config array<string> KeyValues;     //   (SoldierKey): the screens of the ones that differ after it draw again
var config array<DrawnCheck> DrawnChecks;   // checks whose frame the engine has not drawn yet (CheckDrawn)
var config int Rollbacks;               // counts since the game started, for the harness (@waitoptimism)
var config int Reapplied;
var config int Undone;
var config OwnOrder LastUndone;         // the order the last undo took off the screen (CoopGuestSquadSelect.LogDrawn)

// The wall clock of a latency (the game's clock stops with the world)
static function float RealNow()
{
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	return WI != none ? WI.RealTimeSeconds : 0.0;
}

static function int MsSince(float Then)
{
	return int((RealNow() - Then) * 1000);
}

// True while the history holds frames of the guest's own: its fingerprint is not the host's
static function bool Speculating()
{
	return default.OwnFrom > 0;
}

static function int Find(int Seq)
{
	local int i;

	for (i = 0; i < default.Pending.Length; i++)
	{
		if (default.Pending[i].Edit.Seq == Seq)
		{
			return i;
		}
	}
	return INDEX_NONE;
}

static function string Label(OwnOrder Order)
{
	return class'CoopSquadEdit'.static.KindName(Order.Edit.Kind) @ "seq" @ Order.Edit.Seq;
}

static function string PendingList()
{
	local OwnOrder Order;
	local string Out;

	foreach default.Pending(Order)
	{
		Out $= (Out == "" ? "" : ", ") $ Label(Order);
	}
	return Out == "" ? "none" : Out;
}

// Player and sequence pairs (CoopSession.BatchSettles) as "player/sequence" items
static function string Pairs(array<int> Values)
{
	local string Out;
	local int i;

	for (i = 0; i + 1 < Values.Length; i += 2)
	{
		Out $= (i > 0 ? "," : "") $ Values[i] $ "/" $ Values[i + 1];
	}
	return Out;
}

// Guest, CoopSquadEdit.Relays: the order of a click went to the host. True when the click's frame goes into the history as
// the guest's own frame; false in the gap, when it stays out and the order is applied after the batch.
static function bool Clicked(CoopSquadEdit.SquadEdit Edit)
{
	local XComGameState_Item Item;
	local OwnOrder Order;
	local int Frame;

	Order.Edit = Edit;
	Order.ClickedAt = RealNow();
	Order.Who = -1;
	Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Edit.ItemRef));
	if (Item != none && Edit.Kind == class'CoopSquadEdit'.const.EDIT_EQUIP)
	{
		Order.Template = Item.GetMyTemplateName();
	}
	if (default.bGapOpen)
	{
		Order.State = ORDER_GAP;
		default.Pending.AddItem(Order);
		`log("optimistic:" @ Label(Order) @ "waits: the host's batch for frame" @ class'CoopSession'.default.PendingBatch
			@ "is on its way, the change shows after it",, 'CoopSquad');
		return false;
	}
	Frame = `XCOMHISTORY.GetCurrentHistoryIndex() + 1;
	if (default.OwnFrom == 0)
	{
		default.OwnFrom = Frame;
		class'CoopQueuedPopups'.static.SaveOwn();
	}
	Order.State = ORDER_SHOWN;
	default.Pending.AddItem(Order);
	`log("optimistic:" @ Label(Order) @ "shown in frame" @ Frame @ "(own frames from" @ default.OwnFrom $ ")",, 'CoopSquad');
	return true;
}

// Guest, every frame of its Squad Select view: the screens of each new order are checked (CheckShown), and a check of an
// earlier engine frame is logged: the engine draws a frame before it ticks the next one, so the change is on screen then.
static function CheckDrawn()
{
	local DrawnCheck Check;
	local int i;

	while (default.DrawnChecks.Length > 0 && RealNow() > default.DrawnChecks[0].CheckedAt)
	{
		Check = default.DrawnChecks[0];
		default.DrawnChecks.Remove(0, 1);
		`log("optimistic:" @ Check.What @ "drawn" @ MsSince(Check.ClickedAt) @ "ms after the click (" $ Check.Frames
			@ "frames)",, 'CoopSquad');
	}
	for (i = 0; i < default.Pending.Length; i++)
	{
		CheckShown(i);
	}
}

// Pending order i, once, while the history holds its frame: the screens show its change. This runs at the first tick of the
// guest's Squad Select view after the click (in the click's engine frame or the next), or before a rollback takes the
// frame out when that comes first. The log waits for the next engine frame (CheckDrawn).
static function CheckShown(int i)
{
	local OwnOrder Order;
	local DrawnCheck Check;

	Order = default.Pending[i];
	if (Order.bDrawn || Order.State != ORDER_SHOWN || !OnAvenger())
	{
		return;
	}
	default.Pending[i].bDrawn = true;
	if (!Shows(Order))
	{
		`log("optimistic:" @ Label(Order) @ "not drawn" @ MsSince(Order.ClickedAt) @ "ms after the click",, 'CoopSquad');
		return;
	}
	Check.What = Label(Order);
	Check.ClickedAt = Order.ClickedAt;
	Check.CheckedAt = RealNow();
	Check.Frames = Check.CheckedAt > Order.ClickedAt ? 2 : 1;
	default.DrawnChecks.AddItem(Check);
}

// The history holds the order's change, and an open loadout of its soldier lists the item in its slot
static function bool Shows(OwnOrder Order)
{
	local XComGameState_Unit Unit;
	local XComGameState_Item Item;
	local UIArmory_Loadout Loadout;
	local UIArmory_LoadoutItem Row;
	local int i;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Order.Edit.Soldier));
	if (Unit == none)
	{
		return false;
	}
	if (Order.Edit.Kind == class'CoopSquadEdit'.const.EDIT_PROMOTE)
	{
		return class'CoopSquadEdit'.static.Picked(Unit, Order.Edit.Rank, Order.Edit.Branch);
	}
	if (Order.Edit.Kind == class'CoopSquadEdit'.const.EDIT_DROP)
	{
		return Unit.InventoryItems.Find('ObjectID', Order.Edit.ItemRef) == INDEX_NONE;
	}
	if (InStr("," $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, Order.Edit.InvSlot) $ ",", "," $ Order.Template $ ",") == INDEX_NONE)
	{
		return false;
	}
	Loadout = `SCREENSTACK != none ? UIArmory_Loadout(`SCREENSTACK.GetFirstInstanceOf(class'UIArmory_Loadout')) : none;
	if (Loadout == none || Loadout.GetUnitRef().ObjectID != Unit.ObjectID)
	{
		return true;
	}
	for (i = 0; i < Loadout.EquippedList.ItemCount; i++)
	{
		Row = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(i));
		Item = Row != none ? XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Row.ItemRef.ObjectID)) : none;
		if (Row != none && int(Row.EquipmentSlot) == Order.Edit.InvSlot && Item != none && Item.GetMyTemplateName() == Order.Template)
		{
			return true;
		}
	}
	return false;
}

// Guest, "CoopAlign": a host batch is on its way. Its settled orders (player and sequence pairs) are noted, and the guest's
// own frames come out of the history, so the batch lands on the host's exact state. Until it lands, a click adds no frame.
static function BeforeBatch(int Target, array<int> InSettles)
{
	if (class'CoopRole'.static.IsHost())
	{
		return;
	}
	default.Settles = InSettles;
	default.bGapOpen = true;
	if (default.OwnFrom > 0)
	{
		NoteKeys();
		Rollback("before the host's batch for frame" @ Target);
	}
}

// Guest: the guest's own frames out of the history. An order whose screens were not checked yet is checked first when the
// engine drew its click's frame. The frame guard and the queued popups go back to what the history holds below them
// (CoopSession.OnNewGameState handles the frames that take their places again; a popup an undone frame queued goes with
// it). Returns the number of frames taken out.
static function int Rollback(string Why)
{
	local XComGameStateHistory History;
	local int Count, i;

	if (default.OwnFrom == 0)
	{
		return 0;
	}
	for (i = 0; i < default.Pending.Length; i++)
	{
		if (RealNow() > default.Pending[i].ClickedAt)
		{
			CheckShown(i);
		}
	}
	History = `XCOMHISTORY;
	Count = History.GetCurrentHistoryIndex() - (default.OwnFrom - 1);
	if (Count > 0)
	{
		History.ObliterateGameStatesFromHistory(Count);
	}
	class'CoopSession'.default.LastHandledFrame = default.OwnFrom - 1;
	default.OwnFrom = 0;
	class'CoopQueuedPopups'.static.RestoreOwn();
	default.Rollbacks++;
	`log("optimistic: rolled back" @ Count @ "frames" @ Why $ "; pending:" @ PendingList(),, 'CoopSquad');
	return Count;
}

// Guest, after a host batch landed and its fingerprint was compared: the orders it settled are done, an order the host
// refused or found done already goes, and the other orders are applied again on top, in the order they were clicked.
static function AfterBatch()
{
	local array<int> Soldiers;
	local OwnOrder Order;
	local int i;

	if (class'CoopRole'.static.IsHost())
	{
		return;
	}
	if (default.OwnFrom > 0)
	{
		// every host batch comes after its "CoopAlign" (CoopSession.FlushBatch); one that did not landed over own frames
		`log("optimistic: the host's batch for frame" @ class'CoopSession'.default.AppliedBatch @ "landed over own frames from"
			@ default.OwnFrom @ "with no announcement before it",, 'CoopSquad');
	}
	default.bGapOpen = false;
	i = 0;
	while (i < default.Pending.Length)
	{
		Order = default.Pending[i];
		if (Settled(Order.Edit))
		{
			default.Pending.Remove(i, 1);
			class'CoopSquadEdit'.static.Landed(Order.Edit, Order.Template, MsSince(Order.ClickedAt), false);
			`log("optimistic:" @ Label(Order) @ "settled" @ MsSince(Order.ClickedAt) @ "ms after the click",, 'CoopSquad');
			continue;
		}
		if (Order.State == ORDER_DONE)
		{
			default.Pending.Remove(i, 1);
			class'CoopSquadEdit'.static.Landed(Order.Edit, Order.Template, MsSince(Order.ClickedAt), true);
			continue;
		}
		if (Order.State == ORDER_REFUSED)
		{
			default.Pending.Remove(i, 1);
			AddSoldier(Soldiers, Order.Edit.Soldier);
			PlayUndoSound(Order);
			Notice(Order);
			`log("order undone:" @ Label(Order) $ ": why=" $ Order.Why @ "(player" @ Order.Who $ ", host frame" @ Order.HostFrame
				$ "), as the host's batch landed",, 'CoopSquad');
			continue;
		}
		i++;
	}
	default.Settles.Length = 0;
	Reapply("after the host's batch for frame" @ class'CoopSession'.default.AppliedBatch, Soldiers);
	Redraw(Soldiers);
}

// The announced batch settles Edit
static function bool Settled(CoopSquadEdit.SquadEdit Edit)
{
	local int i;

	for (i = 0; i + 1 < default.Settles.Length; i += 2)
	{
		if (default.Settles[i] == Edit.FromSlot && default.Settles[i + 1] == Edit.Seq)
		{
			return true;
		}
	}
	return false;
}

// The guest's shown and gap orders as frames on top of the history, in the order they were clicked, each with the
// builder the host applies it with. One that no longer applies there is undone on screen at once (its soldier joins
// Soldiers); its notice comes with the host's refusal.
static function Reapply(string When, out array<int> Soldiers)
{
	local XComGameState NewState;
	local float Started;
	local int i, Why, Who, Count, First;

	Started = RealNow();
	for (i = 0; i < default.Pending.Length; i++)
	{
		if (default.Pending[i].State != ORDER_SHOWN && default.Pending[i].State != ORDER_GAP)
		{
			continue;
		}
		Who = -1;
		NewState = class'CoopSquadEdit'.static.BuildEdit(default.Pending[i].Edit, Why, Who);
		if (NewState == none)
		{
			default.Pending[i].State = ORDER_HIDDEN;
			default.Pending[i].Why = Why;
			default.Pending[i].Who = Who;
			AddSoldier(Soldiers, default.Pending[i].Edit.Soldier);
			`log("optimistic:" @ Label(default.Pending[i]) @ "no longer applies" @ When $ ": why=" $ Why @ "(player" @ Who
				$ "); undone on screen, the host's answer brings the notice",, 'CoopSquad');
			PlayUndoSound(default.Pending[i]);
			continue;
		}
		if (Count == 0)
		{
			First = `XCOMHISTORY.GetCurrentHistoryIndex() + 1;
		}
		if (default.OwnFrom == 0)
		{
			default.OwnFrom = First;
			class'CoopQueuedPopups'.static.SaveOwn();
		}
		SubmitOwn(NewState);
		if (default.Pending[i].State == ORDER_GAP)
		{
			AddSoldier(Soldiers, default.Pending[i].Edit.Soldier);    // its change shows only now
			default.Pending[i].State = ORDER_SHOWN;
		}
		Count++;
	}
	default.Reapplied += Count;
	if (Count > 0)
	{
		`log("optimistic: re-applied" @ Count @ "orders" @ When @ "in frames" @ First $ "-" $ `XCOMHISTORY.GetCurrentHistoryIndex()
			$ "," @ MsSince(Started) @ "ms; pending:" @ PendingList(),, 'CoopSquad');
	}
	AddChangedSoldiers(Soldiers);
}

// A re-applied order's frame goes into the history the way a click's does, through the game's ruleset (CoopStrategyRuleset
// lets it in: bReapplying). A script test has no game: the frame goes straight in.
static function SubmitOwn(XComGameState NewState)
{
	local WorldInfo WI;
	local XComGameInfo Game;

	WI = class'WorldInfo'.static.GetWorldInfo();
	Game = WI != none ? XComGameInfo(WI.Game) : none;
	if (Game == none || Game.GameRuleset == none)
	{
		`XCOMHISTORY.AddGameStateToHistory(NewState);
		return;
	}
	default.bReapplying = true;
	Game.GameRuleset.SubmitGameState(NewState);
	default.bReapplying = false;
}

// Guest: the host refused order Seq (CoopSquadEdit.REFUSE_*); Who took the thing first, and Frame is the host's newest
// batch then. A shown order is undone now when this machine has that batch and none is on its way, else when the batch
// lands. An order already undone on screen gets its notice. False for an order this machine does not know (one made on
// a history a map change replaced): the caller shows the notice alone.
static function bool Refused(int Seq, int Why, int Who, int Frame)
{
	local OwnOrder Order;
	local int i;

	i = Find(Seq);
	if (i == INDEX_NONE)
	{
		return false;
	}
	default.Pending[i].Why = Why;
	default.Pending[i].Who = Who;
	default.Pending[i].HostFrame = Frame;
	Order = default.Pending[i];
	if (Order.State == ORDER_HIDDEN)
	{
		default.Pending.Remove(i, 1);
		Notice(Order);
		`log("order undone:" @ Label(Order) $ ": why=" $ Why @ "(player" @ Who $ ", host frame" @ Frame
			$ "), undone on screen when it was applied again",, 'CoopSquad');
		return true;
	}
	if (default.bGapOpen || class'CoopSession'.default.AppliedBatch < Frame)
	{
		default.Pending[i].State = ORDER_REFUSED;
		`log("optimistic:" @ Label(Order) @ "refused: why=" $ Why @ "(player" @ Who $ "); undone when the host's batch for frame"
			@ Frame @ "lands",, 'CoopSquad');
		return true;
	}
	default.Pending.Remove(i, 1);
	Rebase(Order, true);
	return true;
}

// Guest: the goal of order Seq holds on the host already (a no change answer, at the host's batch Frame). The order goes
// with no undo, now when this machine has that batch and none is on its way, else when the batch lands. False for an
// order this machine does not know.
static function bool Done(int Seq, int Frame)
{
	local OwnOrder Order;
	local int i;

	i = Find(Seq);
	if (i == INDEX_NONE)
	{
		return false;
	}
	default.Pending[i].HostFrame = Frame;
	Order = default.Pending[i];
	if (Order.State != ORDER_HIDDEN && (default.bGapOpen || class'CoopSession'.default.AppliedBatch < Frame))
	{
		default.Pending[i].State = ORDER_DONE;
		`log("optimistic:" @ Label(Order) @ "holds on the host already; it goes when the host's batch for frame" @ Frame @ "lands",, 'CoopSquad');
		return true;
	}
	default.Pending.Remove(i, 1);
	if (Order.State == ORDER_HIDDEN)
	{
		class'CoopSquadEdit'.static.Landed(Order.Edit, Order.Template, MsSince(Order.ClickedAt), true);
		return true;
	}
	Rebase(Order, false);
	return true;
}

// Order left Pending on the host's answer: the guest's own frames come out and its other orders go in again at once.
// A refusal is undone with the sound and the notice; an order whose goal held is done.
static function Rebase(OwnOrder Order, bool bRefused)
{
	local array<int> Soldiers;
	local float Started;
	local int Frames, Before;

	Started = RealNow();
	NoteKeys(Order.Edit.Soldier);
	Before = default.Reapplied;
	Frames = Rollback("for the host's answer to" @ Label(Order));
	Reapply("after the host's answer to" @ Label(Order), Soldiers);
	class'CoopObjectiveRepair'.static.Repair("rollback");
	Redraw(Soldiers);
	if (!bRefused)
	{
		class'CoopSquadEdit'.static.Landed(Order.Edit, Order.Template, MsSince(Order.ClickedAt), true);
		return;
	}
	PlayUndoSound(Order);
	Notice(Order);
	`log("order undone:" @ Label(Order) $ ": why=" $ Order.Why @ "(player" @ Order.Who $ ", host frame" @ Order.HostFrame
		$ "), rolled back" @ Frames @ "frames, re-applied" @ (default.Reapplied - Before) @ "orders in" @ MsSince(Started) @ "ms",, 'CoopSquad');
}

// The game's negative sound for an undo the player sees, once per order
static function PlayUndoSound(OwnOrder Order)
{
	default.Undone++;
	default.LastUndone = Order;
	if (OnAvenger())
	{
		class'UIUtilities_Sound'.static.PlayNegativeSound();
	}
	`log("optimistic:" @ Label(Order) @ "undone on screen, negative sound",, 'CoopSquad');
}

// The refusal answers the player's click: it shows at once (CoopToastPanel.ShowNow)
static function Notice(OwnOrder Order)
{
	class'CoopToastPanel'.static.ShowNow(class'CoopSquadEdit'.static.RefusalText(Order.Why, Order.Edit.Kind, Order.Who));
}

// What the soldiers of the pending orders (and Also) hold before a rollback (SoldierKey)
static function NoteKeys(optional int Also)
{
	local OwnOrder Order;

	default.KeySoldiers.Length = 0;
	default.KeyValues.Length = 0;
	if (Also > 0)
	{
		default.KeySoldiers.AddItem(Also);
		default.KeyValues.AddItem(SoldierKey(Also));
	}
	foreach default.Pending(Order)
	{
		if (default.KeySoldiers.Find(Order.Edit.Soldier) == INDEX_NONE)
		{
			default.KeySoldiers.AddItem(Order.Edit.Soldier);
			default.KeyValues.AddItem(SoldierKey(Order.Edit.Soldier));
		}
	}
}

// The soldiers noted before the rollback whose items or picks differ now: their screens draw again
static function AddChangedSoldiers(out array<int> Soldiers)
{
	local int i;

	for (i = 0; i < default.KeySoldiers.Length; i++)
	{
		if (SoldierKey(default.KeySoldiers[i]) != default.KeyValues[i])
		{
			AddSoldier(Soldiers, default.KeySoldiers[i]);
		}
	}
	default.KeySoldiers.Length = 0;
	default.KeyValues.Length = 0;
}

// A soldier's items (each with its template) and ability picks
static function string SoldierKey(int UnitID)
{
	local XComGameState_Unit Unit;
	local XComGameState_Item Item;
	local StateObjectReference Ref;
	local string Key;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit == none)
	{
		return "";
	}
	foreach Unit.InventoryItems(Ref)
	{
		Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		Key $= "," $ Ref.ObjectID $ ":" $ (Item != none ? string(Item.GetMyTemplateName()) : "none");
	}
	return Key $ "|" $ Unit.m_SoldierProgressionAbilties.Length;
}

static function AddSoldier(out array<int> Soldiers, int UnitID)
{
	if (UnitID > 0 && Soldiers.Find(UnitID) == INDEX_NONE)
	{
		Soldiers.AddItem(UnitID);
	}
}

// The Avenger's screens are up. `HQPRES needs a world: with none (a template test) it crashes the engine.
static function bool OnAvenger()
{
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	return WI != none && XComHeadquartersGame(WI.Game) != none;
}

// The guest's Squad Select view and the loadout and promotion screens of Soldiers draw the history again
static function Redraw(array<int> Soldiers)
{
	local string List;
	local int UnitID;

	if (Soldiers.Length == 0)
	{
		return;
	}
	foreach Soldiers(UnitID)
	{
		List $= (List == "" ? "" : ",") $ UnitID;
	}
	`log("optimistic: screens drawn again for soldiers" @ List,, 'CoopSquad');
	if (!OnAvenger())
	{
		return;
	}
	class'CoopSquadEdit'.static.RedrawSquad(class'CoopSquadEdit'.static.GuestView());
	class'CoopSquadEdit'.static.RefreshSoldierScreens(Soldiers);
}

// A new map (CoopSession.HookHistory): the history the orders were made on is gone. The host still answers them; an answer
// for an order this machine no longer knows shows only a refusal's notice.
static function Reset(string Why)
{
	if (default.Pending.Length > 0 || default.OwnFrom > 0)
	{
		`log("optimistic: forgot" @ default.Pending.Length @ "orders (" $ PendingList() $ "):" @ Why,, 'CoopSquad');
	}
	default.Pending.Length = 0;
	default.OwnFrom = 0;
	default.bGapOpen = false;
	default.Settles.Length = 0;
	default.bReapplying = false;
	default.KeySoldiers.Length = 0;
	default.KeyValues.Length = 0;
	default.LastUndone.Edit.Seq = 0;
	default.DrawnChecks.Length = 0;
}
