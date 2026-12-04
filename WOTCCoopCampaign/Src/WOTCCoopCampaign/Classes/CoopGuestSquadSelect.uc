//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSquadSelect.uc
//  PURPOSE: A guest's own Squad Select while the host picks the squad. It draws the squad of the history, which the
//           host's batches keep current (CoopSquadEdit.Merged), with the soldiers lined up on the guest's Avenger. The
//           guest's own soldiers keep their weapon and item buttons; those screens' changes go to the host as edits
//           (CoopSquadEdit). Every slot is a CoopGuestSlotItem: Edit, Remove and Promote are off, and every other player's
//           soldier is read-only. Each slot shows its owner (CoopSlotOwner), as the host's screen does, with no arrows. There
//           is no Launch button and no strip button, here or in the loadout above it.
//           The screen draws again only when the squad or its items change (OnBatch), not on every batch of the host.
//           A guest's loadout change shows as pending, in the soldier's slot and in the loadout, until the host's batch
//           with it arrives (PollPending). One the host refuses reads REFUSED in the soldier's slot for a few seconds
//           (REFUSED_SECONDS); the full notice follows on the Avenger (CoopSquadEdit.Refused).
//           The guest opens it from its squad panel (CoopSquadPanel). It is not offered when the host's Squad Select is
//           replaced by a mod's (CoopSquadView.Replaced).
//           The screen itself changes nothing: the base screen's frames (the enter and broadcast event hooks, the
//           squad size adjustment, the squad fill, backpacks, required loadouts, will and skulljack events) are the
//           host's, and its slot, strip, boost, build and launch actions do nothing here. Closing it leaves the mission
//           as it is.
//           Not an edit screen (CoopEditGate.IsEditScreen): it asks for no control.
//---------------------------------------------------------------------------------------
class CoopGuestSquadSelect extends UISquadSelect;

const STRIP_SECONDS = 0.5;         // the owner strips follow the list as the host's do (UIScreenListener_CoopSquadAssign)
const PENDING_SECONDS = 0.25;
const PENDING_SHOWN_SECONDS = 30;  // a change the host has not answered after this long shows no more
const REFUSED_SECONDS = 4;         // how long a refused change shows in the soldier's slot

var bool bClosing;
var string DrawnKey;               // what the screen last drew: the squad, its owners and items (SquadKey)
var int PendingShown;              // the soldier whose slot shows the pending mark; 0 for none
var int RefusedShown;              // the soldier whose slot shows REFUSED; 0 for none
var int RefusedSeq;                // the edit whose refusal was marked
var float RefusedAt;               // when the mark began (CoopSession.Now)
var int SettledItems;              // the slots whose cards were drawn again once their clips existed (SettleSlots)

// Guest: the view opens over the guest's screen while the host is in Squad Select (CoopSquadView)
static function bool Open()
{
	local XComHQPresentationLayer Pres;
	local XComGameState_HeadquartersXCom HQ;
	local string Why;

	Pres = `HQPRES;
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ(true);
	if (Pres == none || HQ == none)
	{
		Why = "not on the Avenger";
	}
	else if (class'CoopRole'.static.IsHost() || !class'CoopSession'.static.IsConnected())
	{
		Why = "not a connected guest";
	}
	else if (class'CoopSquadView'.static.Current() == "" || HQ.MissionRef.ObjectID == 0)
	{
		Why = "the host is not in Squad Select";
	}
	else if (class'CoopSquadView'.static.Replaced())
	{
		Why = "the host's Squad Select is replaced by a mod's";
	}
	else if (Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none)
	{
		Why = "a Squad Select is open";
	}
	if (Why != "")
	{
		`log("guest squad select: not opened:" @ Why,, 'CoopSquad');
		return false;
	}
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopGuestSquadSelect', Pres));
	return true;
}

// UISquadSelect.InitScreen without its frames ("Enter Squad Select Event Hook", "Squad size adjustment from mission
// parameters"), the squad fill and the Launch button
simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local GeneratedMissionData MissionData;
	local int ListX, ListWidth;

	super(UIScreen).InitScreen(InitController, InitMovie, InitName);
	Navigator.HorizontalNavigation = true;
	m_kMissionInfo = Spawn(class'UISquadSelectMissionInfo', self).InitMissionInfo();
	m_kPawnMgr = Spawn(class'UIPawnMgr', Owner);
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	MissionData = XComHQ.GetGeneratedMissionData(XComHQ.MissionRef.ObjectID);
	SoldierSlotCount = Min(class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(GetMissionState()),
		MaxDisplayedSlots);
	SquadCount = Max(MissionData.Mission.SquadCount, 1);
	SquadMinimums = MissionData.Mission.SquadSizeMin;
	while (SquadMinimums.Length < SquadCount)
	{
		SquadMinimums.AddItem(1);
	}
	bBlockSkulljackEvent = true;

	ListWidth = GetTotalSlots() * (class'UISquadSelect_ListItem'.default.width + LIST_ITEM_PADDING);
	ListX = Clamp((Movie.UI_RES_X / 2) - (ListWidth / 2), 10, Movie.UI_RES_X / 2);
	m_kSlotList = Spawn(class'UIList_SquadEditor', self);
	m_kSlotList.InitList('', ListX, -435, Movie.UI_RES_X - 20, 310, true).AnchorBottomLeft();
	m_kSlotList.itemPadding = LIST_ITEM_PADDING;

	`XSTRATEGYSOUNDMGR.PlaySquadSelectMusic();
	bDisableEdit = true;
	bDisableDismiss = true;
	bDisableLoadout = false;
	WorldInfo.MyKismetVariableMgr.RebuildVariableMap();
	UpdateData();
	UpdateNavHelp();
	UpdateMissionInfo();
	UpdateSitRep();
	SetTimer(0.1f, false, nameof(StartPreMissionCinematic));
	SetTimer(STRIP_SECONDS, true, nameof(RefreshStrips));
	SetTimer(PENDING_SECONDS, true, nameof(PollPending));
	if (class'CoopSquadEdit'.default.SentState == class'CoopSquadEdit'.const.SENT_REFUSED)
	{
		RefusedSeq = class'CoopSquadEdit'.default.Sent.Seq;   // an old refusal is not marked again
	}
	XComHeadquartersController(`HQPRES.Owner).SetInputState('None');
	`log("guest squad select: opened for mission" @ XComHQ.MissionRef.ObjectID @ "slots=" $ SoldierSlotCount,, 'CoopSquad');
}

// The base screen's draw, never filling the squad, on slots of the guest's own kind. The base makes its slots only when the
// list is short, so they are made first.
simulated function UpdateData(optional bool bFillSquad)
{
	while (m_kSlotList.ItemCount < GetTotalSlots())
	{
		m_kSlotList.CreateItem(class'CoopGuestSlotItem').InitPanel();
	}
	super.UpdateData(false);
	DrawnKey = SquadKey();
	RefreshStrips();
}

// The owner of each slot, as the host's screen shows it (the screen listener of Squad Select does not reach a subclass)
simulated function RefreshStrips()
{
	SettleSlots();
	class'UIScreenListener_CoopSquadAssign'.static.ShowStrips(self);
}

// A card made in the same draw as its slot has no Flash clip yet: the game's calls that turn off its Edit and Remove
// buttons are lost and the card reads as enabled. Each card is drawn once more when all the slots' clips exist.
simulated function SettleSlots()
{
	local UISquadSelect_ListItem Item;
	local int i;

	if (m_kSlotList == none || m_kSlotList.ItemCount == SettledItems)
	{
		return;
	}
	for (i = 0; i < m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(i));
		if (Item == none || !Item.bIsInited)
		{
			return;
		}
	}
	SettledItems = m_kSlotList.ItemCount;
	for (i = 0; i < m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(i));
		if (Item.bIsVisible)
		{
			Item.UpdateData(Item.SlotIndex);
		}
	}
}

// What the screen draws: the soldiers of the squad in order, each with its owner and the items it holds.
function string SquadKey()
{
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref, ItemRef;
	local string Key;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach HQ.Squad(Ref)
	{
		Key $= "|" $ Ref.ObjectID;
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none)
		{
			Key $= ":" $ class'CoopOwnership'.static.OwnerOf(Unit);
			foreach Unit.InventoryItems(ItemRef)
			{
				Key $= "," $ ItemRef.ObjectID;
			}
		}
	}
	return Key;
}

// True when InGameState, a batch of the host, has a new version of a soldier of the squad or of an item one holds.
function bool Touches(XComGameState InGameState)
{
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref, ItemRef;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach HQ.Squad(Ref)
	{
		if (InGameState.GetGameStateForObjectID(Ref.ObjectID) != none)
		{
			return true;
		}
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit == none)
		{
			continue;
		}
		foreach Unit.InventoryItems(ItemRef)
		{
			if (InGameState.GetGameStateForObjectID(ItemRef.ObjectID) != none)
			{
				return true;
			}
		}
	}
	return false;
}

// CoopSquadEdit.Merged, a batch of the host is in the history: the screen draws again when the squad, an owner or an item
// of the squad changed (it builds the soldiers' models again), not for the host's other changes.
function OnBatch(XComGameState InGameState)
{
	if (SquadKey() == DrawnKey && !Touches(InGameState))
	{
		return;
	}
	class'CoopSquadEdit'.static.RedrawSquad(self);
	`log("guest squad select: drawn again for a batch that changed the squad",, 'CoopSquad');
}

// The soldier whose loadout change waits for the host, or 0
static function int PendingSoldier()
{
	if (class'CoopSquadEdit'.default.SentState != class'CoopSquadEdit'.const.SENT_WAITING
		|| class'CoopSession'.static.Now() - class'CoopSquadEdit'.default.SentAt > PENDING_SHOWN_SECONDS)
	{
		return 0;
	}
	return class'CoopSquadEdit'.default.Sent.Soldier;
}

// The soldier's slot and the loadout show the mark while the change waits and clear it when it lands or is refused. The
// loadout screen took the replaced weapon off the soldier's model when the change was made: the model is made again from
// the history, which still holds the old weapon.
simulated function PollPending()
{
	local UIArmory_Loadout Loadout;
	local int Soldier, Before;

	Soldier = PendingSoldier();
	if (Soldier != PendingShown)
	{
		Before = PendingShown;
		PendingShown = Soldier;
		RefreshSlotOf(Before);
		RefreshSlotOf(Soldier);
		Loadout = UIArmory_Loadout(Movie.Stack.GetFirstInstanceOf(class'UIArmory_Loadout'));
		if (Loadout != none)
		{
			Loadout.UpdateData(Soldier != 0);
		}
		if (Soldier != 0)
		{
			`log("guest squad select: pending mark on soldier" @ Soldier,, 'CoopSquad');
		}
		else
		{
			`log("guest squad select: pending mark off",, 'CoopSquad');
		}
	}
	if (PendingShown != 0)
	{
		MarkLoadout();
	}
	PollRefused();
}

// The refusal of the guest's newest edit marks its soldier's slot REFUSED for REFUSED_SECONDS, then the slot reads as
// before. The refusal is CoopSquadEdit.SentState; the mark's own clock starts when this screen sees it and runs only
// while the screen is on top (the guest may still be in the loadout over it).
simulated function PollRefused()
{
	local int Before;

	if (class'CoopSquadEdit'.default.SentState == class'CoopSquadEdit'.const.SENT_REFUSED
		&& class'CoopSquadEdit'.default.Sent.Seq != RefusedSeq)
	{
		RefusedSeq = class'CoopSquadEdit'.default.Sent.Seq;
		Before = RefusedShown;
		RefusedShown = class'CoopSquadEdit'.default.Sent.Soldier;
		RefusedAt = class'CoopSession'.static.Now();
		RefreshSlotOf(Before);
		RefreshSlotOf(RefusedShown);
		`log("guest squad select: refused mark on soldier" @ RefusedShown,, 'CoopSquad');
	}
	else if (RefusedShown != 0 && Movie.Stack.GetCurrentScreen() == self
		&& class'CoopSession'.static.Now() - RefusedAt > REFUSED_SECONDS)
	{
		Before = RefusedShown;
		RefusedShown = 0;
		RefreshSlotOf(Before);
		`log("guest squad select: refused mark off",, 'CoopSquad');
	}
}

// The soldier's slot reads its state again
simulated function RefreshSlotOf(int UnitID)
{
	local UISquadSelect_ListItem Item;
	local int i;

	for (i = 0; UnitID > 0 && i < m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(i));
		if (Item != none && Item.bIsVisible && Item.GetUnitRef().ObjectID == UnitID)
		{
			Item.UpdateData(Item.SlotIndex);
		}
	}
}

// The row of the loadout's equipped list that holds the item the pending change replaces reads "<slot>  CHANGE PENDING"
simulated function MarkLoadout()
{
	local UIArmory_Loadout Loadout;
	local UIArmory_LoadoutItem Row;
	local int i;

	Loadout = UIArmory_Loadout(Movie.Stack.GetFirstInstanceOf(class'UIArmory_Loadout'));
	if (Loadout == none || Loadout.GetUnitRef().ObjectID != PendingShown)
	{
		return;
	}
	for (i = 0; i < Loadout.EquippedList.ItemCount; i++)
	{
		Row = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(i));
		if (Row == none || !Row.bLoadoutSlot || int(Row.EquipmentSlot) != class'CoopSquadEdit'.default.Sent.InvSlot
			|| (Row.EquipmentSlot == eInvSlot_Utility && Row.ItemRef.ObjectID != class'CoopSquadEdit'.default.Sent.PrevItem))
		{
			continue;
		}
		Row.SetSlotType(class'UIArmory_Loadout'.default.m_strInventoryLabels[int(Row.EquipmentSlot)] $ "  "
			$ class'UIUtilities_Text'.static.GetColoredText(class'CoopGuestSlotItem'.const.PENDING_LABEL, eUIState_Warning));
		return;
	}
}

// CoopContentTests.LogDrawnControls: the pending marks a screenshot shows
static function LogDrawn()
{
	local CoopGuestSquadSelect View;
	local UIArmory_Loadout Loadout;
	local UIArmory_LoadoutItem Row;
	local UISquadSelect_ListItem Item;
	local int i;

	View = class'CoopSquadEdit'.static.GuestView();
	if (View == none)
	{
		return;
	}
	for (i = 0; i < View.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(View.m_kSlotList.GetItem(i));
		if (CoopGuestSlotItem(Item) != none && CoopGuestSlotItem(Item).bPending && class'CoopContentTests'.static.Drawn(Item))
		{
			class'CoopContentTests'.static.LogText('GuestSlotPending', View, "soldier" @ Item.GetUnitRef().ObjectID);
		}
		if (CoopGuestSlotItem(Item) != none && CoopGuestSlotItem(Item).bRefused && class'CoopContentTests'.static.Drawn(Item))
		{
			class'CoopContentTests'.static.LogText('GuestSlotRefused', View, "soldier" @ Item.GetUnitRef().ObjectID);
		}
	}
	Loadout = UIArmory_Loadout(View.Movie.Stack.GetFirstInstanceOf(class'UIArmory_Loadout'));
	if (Loadout != none && Loadout.bItemsStripped && Loadout.bWeaponsStripped && Loadout.bGearStripped && !Loadout.bUseNavHelp)
	{
		class'CoopContentTests'.static.LogText('GuestLoadoutTrimmed', Loadout, "no strip buttons");
	}
	for (i = 0; Loadout != none && i < Loadout.EquippedList.ItemCount; i++)
	{
		Row = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(i));
		if (Row != none && InStr(Row.SlotType, class'CoopGuestSlotItem'.const.PENDING_LABEL) != INDEX_NONE && class'CoopContentTests'.static.Drawn(Row))
		{
			class'CoopContentTests'.static.LogText('GuestLoadoutPending', Loadout, class'CoopContentTests'.static.PlainText(Row.SlotType));
		}
	}
}

simulated function UpdateMissionInfo()
{
	local GeneratedMissionData MissionData;
	local XComGameState_MissionSite MissionState;

	MissionData = XComHQ.GetGeneratedMissionData(XComHQ.MissionRef.ObjectID);
	MissionState = GetMissionState();
	m_kMissionInfo.UpdateData(MissionData.BattleOpName, MissionState.GetMissionObjectiveText(),
		MissionState.GetMissionDifficultyLabel(), MissionState.GetRewardAmountString());
}

simulated function UpdateNavHelp()
{
	local UINavigationHelp NavHelp;

	if (!bIsFocused || `HQPRES == none)
	{
		return;
	}
	NavHelp = `HQPRES.m_kAvengerHUD.NavHelp;
	NavHelp.ClearButtonHelp();
	NavHelp.AddBackButton(CloseScreen);
	NavHelp.Show();
}

// The base screen's walk-away (PreM_Cancel), whose end (PreM_Exit) calls GoToGeoscape; no frame
simulated function CloseScreen()
{
	if (bClosing)
	{
		return;
	}
	bClosing = true;
	`XCOMGRI.DoRemoteEvent('PreM_Cancel');
	`HQPRES.m_kAvengerHUD.NavHelp.ClearButtonHelp();
	Hide();
	SetTimer(5.0f, false, nameof(GoToGeoscape));
}

// Leaves the mission and the squad as they are (the base screen clears XComHQ.MissionRef and cancels the mission)
function GoToGeoscape()
{
	if (Movie.Stack.GetScreen(class'CoopGuestSquadSelect') != self)
	{
		return;
	}
	ClearTimer(nameof(GoToGeoscape));
	`XCOMGRI.DoRemoteEvent('CIN_UnhideArmoryStaff');
	Movie.Stack.Pop(self);
	`log("guest squad select: closed",, 'CoopSquad');
}

simulated function BlastBackpacks() {}
simulated function ValidateRequiredLoadouts() {}
simulated function MakeWoundedSoldierItemsAvailable() {}
simulated function TriggerEventsForWillStates() {}
simulated function SkulljackEvent() {}
simulated function CreatePendingStates() {}
simulated function StoreGameStateChanges() {}
simulated function ChangeSlot(optional StateObjectReference UnitRef) {}
simulated function ClearSquad() {}
simulated function OnStripItems() {}
simulated function OnStripGear() {}
simulated function OnStripWeapons() {}
simulated function OnBuildItems() {}
simulated function OnBoostSoldier() {}
simulated function OnSimCombat() {}
simulated function OnNextSquad(UIButton Button) {}
simulated function OnLaunchMission(UIButton Button) {}
simulated function PausePsiOperativeTraining() {}
function CreateOrUpdateLaunchButton() {}
