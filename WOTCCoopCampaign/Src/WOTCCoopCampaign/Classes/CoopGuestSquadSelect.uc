//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSquadSelect.uc
//  PURPOSE: Spike (Q88): a guest's own Squad Select while the host picks the squad. It draws the squad of the
//           history, which the host's batches keep current (CoopSquadEdit.Merged), with the soldiers lined up on the
//           guest's Avenger. The guest's own soldiers keep their weapon and item buttons; those screens' changes go to
//           the host as edits (CoopSquadEdit). Every other player's soldier is read-only, and there is no Launch button.
//           The screen itself changes nothing: the base screen's frames (the enter and broadcast event hooks, the
//           squad size adjustment, the squad fill, backpacks, required loadouts, will and skulljack events) are the
//           host's, and its slot, strip, boost, build and launch actions do nothing here. Closing it leaves the mission
//           as it is.
//           Not an edit screen (CoopEditGate.IsEditScreen): it asks for no control.
//---------------------------------------------------------------------------------------
class CoopGuestSquadSelect extends UISquadSelect;

var bool bClosing;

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
	XComHeadquartersController(`HQPRES.Owner).SetInputState('None');
	`log("guest squad select: opened for mission" @ XComHQ.MissionRef.ObjectID @ "slots=" $ SoldierSlotCount,, 'CoopSquad');
}

// The base screen's draw, never filling the squad; then every other player's soldier is read-only
simulated function UpdateData(optional bool bFillSquad)
{
	local UISquadSelect_ListItem Item;
	local XComGameState_Unit Unit;
	local int i, MySlot;

	super.UpdateData(false);
	MySlot = class'CoopRole'.static.LocalSlot();
	for (i = 0; i < m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(i));
		if (Item == none || Item.SlotIndex < 0 || Item.SlotIndex >= XComHQ.Squad.Length)
		{
			continue;
		}
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[Item.SlotIndex].ObjectID));
		if (Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) != MySlot)
		{
			Item.UpdateData(Item.SlotIndex, true, true, true);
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
