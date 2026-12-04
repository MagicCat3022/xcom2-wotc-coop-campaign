//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadLend.uc
//  PURPOSE: A guest changes its own soldiers in the squad while the host picks it. Squad Select is the host's screen and
//           holds control; a guest's soldier request (CoopSession.REQUEST_SOLDIER) for one of its soldiers in the squad
//           gets control lent at once (Lends, Lend). The host's Squad Select waits under a dialog that names what the
//           guest changes ("Bob is changing Sgt. Hicks's loadout"), with a Take control back button.
//           Once the guest has control (its "CoopBatonAck") the host asks for it back. The guest's soldier screen holds
//           that request until it closes (CoopEditGate.ReleaseDeferred), and the grant brings the guest's changes. With
//           control back the host's Squad Select draws its soldiers again from the history (Returned).
//           Take control back sends "CoopBatonRecall": the guest's edit screens close, and control comes back the same way.
//           The guests' squad panel (CoopSquadPanel) has a loadout button for each of their soldiers in the squad.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopSquadLend extends Object config(CoopCampaign);

var config bool bLent;       // host: control is lent to player LendTo for LendSoldier, LendWork (CoopActivity.WorkCode)
var config int LendTo;
var config int LendSoldier;
var config int LendWork;
var config bool bAskedBack;   // host: the request for control back is out
var config bool bRecalled;    // host: Take control back was pressed

// Host: lend control to player FromSlot for SoldierID. FromSlot is connected. Squad Select is open, with no other edit
// screen of the host's, no scan and no flight; the soldier is in the squad and belongs to that player; no prompt is up
// and the dialog can show (CanShowLock).
static function bool Lends(int FromSlot, int SoldierID)
{
	local UIScreen Screen;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;

	if (!class'CoopRole'.static.IsHost() || `SCREENSTACK == none || `SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect') == none
		|| class'CoopRole'.default.ConnectedSlots.Find(FromSlot) == INDEX_NONE || !CanShowLock()
		|| class'CoopEditGate'.static.AvengerFlying() || class'CoopGeoWatch'.static.Scanning() || class'CoopBatonPrompt'.default.bOpen)
	{
		return false;
	}
	foreach `SCREENSTACK.Screens(Screen)
	{
		if (!Screen.IsA('UISquadSelect') && class'CoopEditGate'.static.IsEditScreen(Screen))
		{
			return false;
		}
	}
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierID));
	return XComHQ != none && Unit != none && XComHQ.Squad.Find('ObjectID', SoldierID) != INDEX_NONE
		&& class'CoopOwnership'.static.OwnerOf(Unit) == FromSlot;
}

// Host: the dialog goes up first, so the frame Squad Select writes as it loses the focus goes out with the grant.
static function Lend(int FromSlot, int SoldierID, int Work)
{
	default.bLent = true;
	default.LendTo = FromSlot;
	default.LendSoldier = SoldierID;
	default.LendWork = Work;
	default.bAskedBack = false;
	default.bRecalled = false;
	`log("squad select: control lent to player" @ FromSlot @ "for" @ class'CoopActivity'.static.SoldierWork(SoldierID, Work)
		@ "(soldier" @ SoldierID $ ")",, 'CoopSquad');
	ShowLock();
	class'CoopSession'.static.GrantBaton(FromSlot, class'CoopSession'.const.REQUEST_SOLDIER, SoldierID, Work);
}

static function bool Lending()
{
	return default.bLent;
}

// The dialog over Squad Select needs a presentation layer and no other progress dialog on it.
static function bool CanShowLock()
{
	return `HQPRES != none && !`HQPRES.IsInState('State_ProgressDialog');
}

// Host: the dialog over Squad Select while the guest has control.
static function ShowLock()
{
	local TProgressDialogData Data;
	local CoopSquadLend Lend;
	local string Name;

	if (!CanShowLock())
	{
		return;
	}
	Name = class'CoopRoster'.static.DisplayName(default.LendTo);
	Lend = new class'CoopSquadLend';
	Data.strTitle = Name @ "is changing" @ class'CoopActivity'.static.SoldierWork(default.LendSoldier, default.LendWork);
	Data.strDescription = default.bRecalled ? "You take control back. " $ Name $ "'s screen closes."
		: "Squad Select shows the change when" @ Name @ "closes the screen.";
	Data.strAbortButtonText = "Take control back";
	Data.fnCallback = Lend.OnTakeBack;
	`HQPRES.UIProgressDialog(Data);
	`log("squad select: dialog up:" @ Data.strTitle,, 'CoopSquad');
}

// The dialog's button (and Escape): the dialog closed itself before this runs. The guest's screens close, and the
// dialog stays up until control is back. A guest that is gone ends the lend instead (EndIfGone).
function OnTakeBack()
{
	local array<byte> Params;

	if (!default.bLent || EndIfGone())
	{
		return;
	}
	`log("squad select: the host takes control back from player" @ default.LendTo,, 'CoopSquad');
	default.bRecalled = true;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.LendTo, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonRecall", Params);
	ShowLock();
}

// Host, CoopSession: a grant was acknowledged (an ack from a guest that is not live is not one: its game is not counted).
// The guest has the lent control: ask for it back, which its soldier
// screen holds until it closes. Asked earlier, the guest would not hold control yet and answer "CoopBatonNotMine".
static function Acked()
{
	if (!default.bLent || default.bAskedBack || class'CoopSession'.default.bHasBaton
		|| class'CoopSession'.default.HolderSlot != default.LendTo || !class'CoopRole'.static.LiveGuest(default.LendTo))
	{
		return;
	}
	default.bAskedBack = true;
	`log("squad select: player" @ default.LendTo @ "has control; asking for it back",, 'CoopSquad');
	class'CoopSession'.static.RequestBaton(true);
}

// Host: the lent guest is not connected (CoopRole.ConnectedSlots), so nobody can return control: the lend ends and its
// dialog closes, and the host takes control when it does not hold it. True when the lend ended. Called when the
// dialog's button is pressed and when the roll call finds guests gone (CoopSession.GuestsGone).
static function bool EndIfGone()
{
	local array<byte> Params;

	if (!default.bLent || class'CoopRole'.default.ConnectedSlots.Find(default.LendTo) != INDEX_NONE)
	{
		return false;
	}
	`log("squad select: player" @ default.LendTo @ "is gone; the lend ends",, 'CoopSquad');
	if (class'CoopSession'.default.bHasBaton)
	{
		default.bLent = false;
		class'CoopEditGate'.static.CloseWaitDialog();
		return true;
	}
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.static.SetBaton(true);
	`XCOMNETMANAGER.SendRemoteCommand("CoopBatonTaken", Params);
	return true;
}

// Host, CoopSession.SetBaton: control is back. Squad Select draws every soldier again from the history, whether the
// dialog or another screen is above it (UpdateData does not depend on the focus; a redraw that waits for the focus,
// UISquadSelect.OnReceiveFocus, waits for every screen above to close).
static function Returned()
{
	local UISquadSelect Squad;
	local UISquadSelect_ListItem Item;
	local int i;

	if (!default.bLent)
	{
		return;
	}
	default.bLent = false;
	`log("squad select: control back from player" @ default.LendTo,, 'CoopSquad');
	Squad = `SCREENSTACK != none ? UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect')) : none;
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

// Guest, "CoopBatonRecall": the host takes back the control it lent. The edit screens close; the last one to close
// grants control back (CoopEditGate.ReleaseDeferred), or the host's request does once it comes.
static function Recalled()
{
	local array<UIScreen> Screens;
	local UIScreen Screen;

	`log("squad select: the host takes control back",, 'CoopSquad');
	class'CoopRoster'.static.Toast(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		@ "took control back");
	class'CoopEditGate'.static.CloseWaitDialog();
	if (`SCREENSTACK == none)
	{
		return;
	}
	foreach `SCREENSTACK.Screens(Screen)
	{
		if (class'CoopEditGate'.static.IsEditScreen(Screen))
		{
			Screens.AddItem(Screen);
		}
	}
	foreach Screens(Screen)
	{
		Screen.CloseScreen();
	}
}

// Guest: its soldiers in the squad the host picks (CoopSquadView): the squad panel's loadout buttons, by squad slot
// (0 where the slot is not this player's).
static function array<int> OwnSquadSoldiers()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local array<int> IDs;
	local int i, MySlot;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		return IDs;
	}
	MySlot = class'CoopRole'.static.LocalSlot();
	for (i = 0; i < XComHQ.Squad.Length; i++)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[i].ObjectID));
		IDs.AddItem((Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) == MySlot) ? Unit.ObjectID : 0);
	}
	return IDs;
}
