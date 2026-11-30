//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowLists.uc
//  PURPOSE: The list screens for follow mode (CoopFollowScreens): research, Proving Ground, training, build
//           items and facilities, facility upgrades, storage, recruits, personnel.
//           The entry fields of each screen:
//             UIChooseResearch         Tab 0 research, 1 Shadow Chamber; SelectedID the tech
//             UIChooseProject          SelectedID the tech
//             UIOfficerTrainingSchool  ObjectID the Guerrilla Tactics School; SelectedTemplate the soldier unlock
//             UIChooseClass            ObjectID the rookie; SelectedTemplate the soldier class
//             UIChoosePsiAbility       ObjectID the psi operative; SelectedTemplate the ability
//             UIInventory_BuildItems   Tab the item tab (EUIItemType); SelectedTemplate the item
//             UIBuildFacilities        nothing: its selection is the mouse-over of the facility grid
//             UIChooseFacility         ObjectID the room; SelectedTemplate the facility
//             UIChooseUpgrade          ObjectID the facility; SelectedTemplate the upgrade
//             UIInventory_Storage      SelectedID the item
//             UIRecruitSoldiers        SelectedID the recruit
//             UIPersonnel and the Avenger's subclasses: ObjectID the staff slot it fills (0: none), Tab the tab
//             shown (EUIPersonnelType), Extra the list type (EUIPersonnelType); SelectedID the unit
//           A selection names an object or a template, never a row: the two players' lists can sort differently.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopFollowLists extends Object config(CoopCampaign);

// True while Open pushes a screen: CoopStrategyRuleset then drops the frames DroppedChanges names (DropsFrame)
var config bool bDropFrames;

// The frames these screens submit on their own while they open. The follower needs none of them: the holder submits
// its own, and those reach the follower in merges. None of them rolls or changes a history object before it is
// submitted, and their only listeners run once it is (ELD_OnStateSubmitted narrative triggers,
// X2StrategyElement_DefaultObjectives).
// - UIChooseResearch.OpenScreenEvent, UIInventory_BuildItems.OpenScreenEvent: an event that only narrative triggers
//   listen to
// - UIChooseFacility.InitScreen while power is red: the same, for the low power warning
var array<string> DroppedChanges;

// The exact classes of the screens this family mirrors
var array<name> MirroredClasses;

static function bool Read(UIScreen Screen, out CoopFollow.FollowEntry Entry)
{
	local UIPersonnel Personnel;
	local UIList List;

	if (!Handles(Screen.Class.Name))
	{
		return false;
	}
	Entry = class'CoopFollow'.static.NewEntry(Screen.Class.Name);
	switch (Screen.Class.Name)
	{
	case 'UIChooseResearch':
		Entry.Tab = UIChooseResearch(Screen).bShadowChamber ? 1 : 0;
		break;
	case 'UIOfficerTrainingSchool':
		Entry.ObjectID = UIOfficerTrainingSchool(Screen).FacilityRef.ObjectID;
		break;
	case 'UIChooseClass':
		Entry.ObjectID = UIChooseClass(Screen).m_UnitRef.ObjectID;
		break;
	case 'UIChoosePsiAbility':
		Entry.ObjectID = UIChoosePsiAbility(Screen).m_UnitRef.ObjectID;
		break;
	case 'UIInventory_BuildItems':
		Entry.Tab = UIInventory_BuildItems(Screen).SelectedTab;
		break;
	case 'UIChooseFacility':
		Entry.ObjectID = UIChooseFacility(Screen).m_RoomRef.ObjectID;
		break;
	case 'UIChooseUpgrade':
		Entry.ObjectID = UIChooseUpgrade(Screen).m_FacilityRef.ObjectID;
		break;
	default:
		Personnel = UIPersonnel(Screen);
		if (Personnel != none)
		{
			Entry.ObjectID = Personnel.SlotRef.ObjectID;
			Entry.Tab = Personnel.m_eCurrentTab;
			Entry.Extra = Personnel.m_eListType;
		}
	}
	List = ScreenList(Screen);
	if (List != none && List.SelectedIndex >= 0 && List.SelectedIndex < List.ItemCount)
	{
		RowSelection(Screen, List.SelectedIndex, Entry);
	}
	return true;
}

static function bool Handles(name ScreenClass)
{
	return default.MirroredClasses.Find(ScreenClass) != INDEX_NONE;
}

// Pushes the screen as the holder's opener does, without the opener's checks and frames. The opener of
// UIChooseResearch shows a popup instead while a Shadow Chamber project runs, the one of UIBuildFacilities submits a
// frame, and each does nothing while a screen of its class is in the stack. None for the research list while building
// it would roll a breakthrough tech (ResearchRolls): the holder's pick reaches this copy in a merge.
static function UIScreen Open(const out CoopFollow.FollowEntry Entry)
{
	local XComHQPresentationLayer Pres;
	local XComGameStateHistory History;
	local UIScreen Screen;
	local UIMovie Movie;
	local StateObjectReference FacilityRef;

	Pres = `HQPRES;
	History = `XCOMHISTORY;
	switch (Entry.ScreenClass)
	{
	case 'UIChooseResearch':
		if (Entry.Tab != 1 && ResearchRolls())
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIChooseResearch', Pres);
		if (Entry.Tab == 1)
		{
			UIChooseResearch(Screen).SetShadowChamber();
		}
		Movie = Pres.Get3DMovie();
		break;
	case 'UIChooseProject':
		Screen = Pres.Spawn(class'UIChooseProject', Pres);
		Movie = Pres.Get3DMovie();
		break;
	case 'UIOfficerTrainingSchool':
		if (XComGameState_FacilityXCom(History.GetGameStateForObjectID(Entry.ObjectID)) == none)
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIOfficerTrainingSchool', Pres);
		UIOfficerTrainingSchool(Screen).FacilityRef.ObjectID = Entry.ObjectID;
		Movie = Pres.Get3DMovie();
		break;
	case 'UIChooseClass':
		if (XComGameState_Unit(History.GetGameStateForObjectID(Entry.ObjectID)) == none)
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIChooseClass', Pres);
		UIChooseClass(Screen).m_UnitRef.ObjectID = Entry.ObjectID;
		Movie = Pres.Get3DMovie();
		break;
	case 'UIChoosePsiAbility':
		if (XComGameState_Unit(History.GetGameStateForObjectID(Entry.ObjectID)) == none)
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIChoosePsiAbility', Pres);
		UIChoosePsiAbility(Screen).m_UnitRef.ObjectID = Entry.ObjectID;
		break;
	case 'UIInventory_BuildItems':
		Screen = Pres.Spawn(class'UIInventory_BuildItems', Pres);
		Movie = Pres.Get3DMovie();
		break;
	case 'UIBuildFacilities':
		Screen = Pres.Spawn(class'UIBuildFacilities', Pres);
		break;
	case 'UIChooseFacility':
		if (XComGameState_HeadquartersRoom(History.GetGameStateForObjectID(Entry.ObjectID)) == none)
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIChooseFacility', Pres);
		UIChooseFacility(Screen).m_RoomRef.ObjectID = Entry.ObjectID;
		break;
	case 'UIChooseUpgrade':
		if (XComGameState_FacilityXCom(History.GetGameStateForObjectID(Entry.ObjectID)) == none)
		{
			return none;
		}
		Screen = Pres.Spawn(class'UIChooseUpgrade', Pres);
		FacilityRef.ObjectID = Entry.ObjectID;
		UIChooseUpgrade(Screen).SetFacility(FacilityRef);
		break;
	case 'UIInventory_Storage':
		Screen = Pres.Spawn(class'UIInventory_Storage', Pres);
		Movie = Pres.Get3DMovie();
		break;
	case 'UIRecruitSoldiers':
		Screen = Pres.Spawn(class'UIRecruitSoldiers', Pres);
		break;
	case 'UIPersonnel':
		Screen = Pres.Spawn(class'UIPersonnel', Pres);
		break;
	case 'UIPersonnel_Armory':
		Screen = Pres.Spawn(class'UIPersonnel_Armory', Pres);
		break;
	case 'UIPersonnel_BarMemorial':
		Screen = Pres.Spawn(class'UIPersonnel_BarMemorial', Pres);
		break;
	case 'UIPersonnel_LivingQuarters':
		Screen = Pres.Spawn(class'UIPersonnel_LivingQuarters', Pres);
		break;
	case 'UIPersonnel_TrainingCenter':
		Screen = Pres.Spawn(class'UIPersonnel_TrainingCenter', Pres);
		break;
	default:
		return none;
	}
	if (UIPersonnel(Screen) != none)
	{
		UIPersonnel(Screen).m_eListType = Entry.Extra;
		UIPersonnel(Screen).SlotRef.ObjectID = Entry.ObjectID;
	}
	default.bDropFrames = true;
	Pres.ScreenStack.Push(Screen, Movie);
	default.bDropFrames = false;
	Select(Screen, Entry);
	return Screen;
}

static function bool Select(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	local CoopFollow.FollowEntry Shown;

	Read(Screen, Shown);
	if (Shown.ObjectID != Entry.ObjectID || Shown.Extra != Entry.Extra)
	{
		return false;
	}
	if (Shown.Tab != Entry.Tab && !SwitchTab(Screen, Entry.Tab))
	{
		return false;
	}
	SelectRow(ScreenList(Screen), EntryRow(Screen, Entry), false);
	return true;
}

// Rebuilds the screen's list when a merge changed an object the screen shows, then selects the entry's row again. The
// research list closes instead while rebuilding it would roll a breakthrough tech (ResearchRolls).
static function Redraw(UIScreen Screen, const out CoopFollow.FollowEntry Entry, const out array<int> Changed)
{
	local array<int> Shown;
	local string Objects;
	local int ID;

	Shown = ShownObjects(Screen);
	foreach Changed(ID)
	{
		if (Shown.Find(ID) != INDEX_NONE)
		{
			Objects $= (Objects == "" ? "" : ",") $ ID;
		}
	}
	if (Objects == "")
	{
		return;
	}
	if (UIChooseResearch(Screen) != none && !UIChooseResearch(Screen).bShadowChamber && ResearchRolls())
	{
		`log("follow: closed UIChooseResearch: its list would roll a breakthrough tech",, 'CoopFollow');
		Close(Screen);
		return;
	}
	switch (Screen.Class.Name)
	{
	case 'UIChooseResearch':
	case 'UIChooseProject':
	case 'UIOfficerTrainingSchool':
	case 'UIChooseClass':
	case 'UIChoosePsiAbility':
		// the screen keeps the XComHQ it had when it opened
		UISimpleCommodityScreen(Screen).XComHQ = `XCOMHQ;
		UISimpleCommodityScreen(Screen).GetItems();
		UISimpleCommodityScreen(Screen).PopulateData();
		break;
	case 'UIInventory_BuildItems':
		UIInventory_BuildItems(Screen).XComHQ = `XCOMHQ;
		UIInventory_BuildItems(Screen).PopulateGameData();
		UIInventory_BuildItems(Screen).SwitchTab(UIInventory_BuildItems(Screen).SelectedTab, true);
		break;
	case 'UIInventory_Storage':
		UIInventory_Storage(Screen).XComHQ = `XCOMHQ;
		UIInventory_Storage(Screen).PopulateData();
		break;
	case 'UIChooseFacility':
		UIChooseFacility(Screen).PopulateList();
		break;
	case 'UIChooseUpgrade':
		UIChooseUpgrade(Screen).RefreshAvailableUpgrades();
		UIChooseUpgrade(Screen).PopulateList();
		break;
	case 'UIRecruitSoldiers':
		UIRecruitSoldiers(Screen).UpdateData();
		break;
	default:
		UIPersonnel(Screen).RefreshData();
	}
	// forced: a rebuilt list can keep its selected index while the costs and details of that row changed
	SelectRow(ScreenList(Screen), EntryRow(Screen, Entry), true);
	`log("follow: redraw" @ Screen.Class.Name @ "objects=" $ Objects,, 'CoopFollow');
}

static function Close(UIScreen Screen)
{
	if (UIChooseFacility(Screen) != none)
	{
		// also hides the facility the screen previews in the room
		UIChooseFacility(Screen).OnCancel();
	}
	else
	{
		Screen.CloseScreen();
	}
}

// Harness steps for the holder:
//   fopen research|shadowchamber|project|gts|chooseclass|psi|builditems|buildfacilities|choosefacility|
//         upgradefacility|storage|recruit|personnel [all]
//   fselect <n>  selects row n of the top screen's list
//   ftab <n>     shows tab n of the top screen (build items, the personnel list of "fopen personnel all")
static function bool Drive(string Cmd)
{
	local array<string> Parts;
	local UIScreen Top;
	local UIList List;
	local int N;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length < 2)
	{
		return false;
	}
	if (Parts[0] ~= "fopen")
	{
		return DriveOpen(Cmd, Parts[1], Parts.Length > 2 ? Parts[2] : "");
	}
	if (!(Parts[0] ~= "fselect" || Parts[0] ~= "ftab"))
	{
		return false;
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Top == none || !Handles(Top.Class.Name))
	{
		return false;
	}
	N = int(Parts[1]);
	if (Parts[0] ~= "ftab")
	{
		if (!SwitchTab(Top, N))
		{
			`log("fdrive:" @ Cmd @ "failed:" @ Top.Class.Name @ "has no tab" @ N,, 'CoopFollow');
			return true;
		}
	}
	else
	{
		List = ScreenList(Top);
		if (List == none)
		{
			`log("fdrive:" @ Cmd @ "failed:" @ Top.Class.Name @ "has no list",, 'CoopFollow');
			return true;
		}
		if (N < 0 || N >= List.ItemCount)
		{
			`log("fdrive:" @ Cmd @ "failed: the list has" @ List.ItemCount @ "rows",, 'CoopFollow');
			return true;
		}
		SelectRow(List, N, false);
	}
	`log("fdrive:" @ Cmd @ "top=" $ Top.Class.Name,, 'CoopFollow');
	return true;
}

// "fopen <Key> [<Arg>]": opens the screen through the opener the player's button calls. False when Key is not one
// of this family's.
static function bool DriveOpen(string Cmd, string Key, string Arg)
{
	local XComHQPresentationLayer Pres;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameStateHistory History;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref, SlotRef;
	local UIScreen Top;
	local name Expected;
	local string Why;
	local int i;

	Pres = `HQPRES;
	XComHQ = `XCOMHQ;
	History = `XCOMHISTORY;
	switch (Locs(Key))
	{
	case "research":
		Expected = 'UIChooseResearch';
		Pres.UIChooseResearch();
		break;
	case "shadowchamber":
		Expected = 'UIChooseResearch';
		if (!XComHQ.HasFacilityByName('ShadowChamber'))
		{
			Why = "no Shadow Chamber";
			break;
		}
		Pres.UIChooseShadowProject();
		break;
	case "project":
		Expected = 'UIChooseProject';
		if (!XComHQ.HasFacilityByName('ProvingGround'))
		{
			Why = "no Proving Ground";
			break;
		}
		Pres.UIChooseProject();
		break;
	case "gts":
		Expected = 'UIOfficerTrainingSchool';
		Facility = XComHQ.GetFacilityByName('OfficerTrainingSchool');
		if (Facility == none)
		{
			Why = "no Guerrilla Tactics School";
			break;
		}
		Pres.UIOfficerTrainingSchool(Facility.GetReference());
		break;
	case "chooseclass":
		Expected = 'UIChooseClass';
		Unit = SoldierOfClass(XComHQ, 'Rookie');
		if (Unit == none)
		{
			Why = "no rookie";
			break;
		}
		Pres.UIChooseClass(Unit.GetReference());
		break;
	case "psi":
		Expected = 'UIChoosePsiAbility';
		Unit = SoldierOfClass(XComHQ, 'PsiOperative');
		Facility = XComHQ.GetFacilityByName('PsiChamber');
		if (Unit == none || Facility == none)
		{
			Why = "no psi operative or no Psi Lab";
			break;
		}
		for (i = 0; i < Facility.StaffSlots.Length && SlotRef.ObjectID == 0; i++)
		{
			Slot = Facility.GetStaffSlot(i);
			if (Slot.IsSoldierSlot() && Slot.IsSlotEmpty())
			{
				SlotRef = Slot.GetReference();
			}
		}
		if (SlotRef.ObjectID == 0)
		{
			Why = "no empty soldier slot in the Psi Lab";
			break;
		}
		Pres.UIChoosePsiAbility(Unit.GetReference(), SlotRef);
		break;
	case "builditems":
		Expected = 'UIInventory_BuildItems';
		Pres.UIBuildItem();
		break;
	case "buildfacilities":
		Expected = 'UIBuildFacilities';
		Pres.UIBuildFacilities();
		break;
	case "choosefacility":
		// a room the build mode of the facility grid opens it for (UIFacilityGrid_FacilityOverlay.OnConfirm)
		Expected = 'UIChooseFacility';
		for (i = 0; i < XComHQ.Rooms.Length; i++)
		{
			Room = XComHQ.GetRoom(i);
			if (Room != none && !Room.HasFacility() && !Room.UnderConstruction && !Room.ConstructionBlocked && !Room.Locked)
			{
				break;
			}
			Room = none;
		}
		if (Room == none)
		{
			Why = "no empty room";
			break;
		}
		Pres.UIChooseFacility(Room.GetReference());
		break;
	case "upgradefacility":
		Expected = 'UIChooseUpgrade';
		foreach XComHQ.Facilities(Ref)
		{
			Facility = XComGameState_FacilityXCom(History.GetGameStateForObjectID(Ref.ObjectID));
			if (Facility != none && Facility.CanUpgrade())
			{
				break;
			}
			Facility = none;
		}
		if (Facility == none)
		{
			Why = "no facility with an upgrade";
			break;
		}
		Pres.UIFacilityUpgrade(Facility.GetReference());
		break;
	case "storage":
		Expected = 'UIInventory_Storage';
		Pres.UIInventory_Storage();
		break;
	case "recruit":
		// UIFacility_Armory.Recruit
		Expected = 'UIRecruitSoldiers';
		Pres.ScreenStack.Push(Pres.Spawn(class'UIRecruitSoldiers', Pres));
		break;
	case "personnel":
		if (Arg ~= "all")
		{
			// the crew list of the Avenger's shortcuts
			Expected = 'UIPersonnel';
			Pres.UIPersonnel();
		}
		else
		{
			Expected = 'UIPersonnel_Armory';
			Pres.UIPersonnel_Armory();
		}
		break;
	default:
		return false;
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Why == "" && (Top == none || Top.Class.Name != Expected))
	{
		Why = "the top screen is" @ (Top != none ? string(Top.Class.Name) : "none");
	}
	if (Why != "")
	{
		`log("fdrive:" @ Cmd @ "failed:" @ Why,, 'CoopFollow');
	}
	else
	{
		`log("fdrive:" @ Cmd @ "top=" $ Top.Class.Name,, 'CoopFollow');
	}
	return true;
}

// True when NewStates holds a frame DroppedChanges names and Open submitted it (bDropFrames).
// CoopStrategyRuleset.SubmitGameStates asks this for a player without the baton.
static function bool DropsFrame(const out array<XComGameState> NewStates)
{
	local XComGameState NewState;
	local XComGameStateContext_ChangeContainer Context;

	if (!default.bDropFrames)
	{
		return false;
	}
	foreach NewStates(NewState)
	{
		Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
		if (Context != none && default.DroppedChanges.Find(Context.ChangeInfo) != INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}

// True when XComGameState_HeadquartersXCom.GetAvailableTechsForResearch(false, bMeetsRequirements) would pick a
// breakthrough tech on this copy now: no breakthrough tech is set, no tech passes the function's own test, and a
// breakthrough tech is there to pick. The pick rolls SYNC_RAND and puts the tech into the list the function returns
// before it submits its frame, so the list is not the holder's even when the frame is dropped. The calls here only
// read; they are the calls the function makes before it picks.
static function bool ResearchRolls(optional bool bMeetsRequirements)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech, CurrentTech;
	local X2TechTemplate Template;
	local array<StateObjectReference> Breakthroughs;

	XComHQ = `XCOMHQ;
	if (XComHQ.CurrentBreakthroughTech.ObjectID != 0)
	{
		return false;
	}
	History = `XCOMHISTORY;
	// the function skips the tech of the research project; none without one
	CurrentTech = XComHQ.GetCurrentResearchTech();
	foreach History.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		Template = Tech.GetMyTemplate();
		if (Template != none && (CurrentTech == none || Tech.ObjectID != CurrentTech.ObjectID)
			&& XComHQ.IsTechAvailableForResearch(Tech.GetReference(), false)
			&& (!bMeetsRequirements || XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost,
				XComHQ.ResearchCostScalars, 0.0, Template.AlternateRequirements)))
		{
			return false;
		}
	}
	// read into a variable first: Length of an array a call returns reads 0 here
	Breakthroughs = XComHQ.GetAvailableBreakthroughTechs(true);
	return Breakthroughs.Length > 0;
}

// The list of the screen; none for UIBuildFacilities, which has no list of its own
static function UIList ScreenList(UIScreen Screen)
{
	if (UIInventory(Screen) != none)
	{
		return UIInventory(Screen).List;
	}
	if (UIChooseFacility(Screen) != none)
	{
		return UIChooseFacility(Screen).m_List;
	}
	if (UIChooseUpgrade(Screen) != none)
	{
		return UIChooseUpgrade(Screen).m_List;
	}
	if (UIRecruitSoldiers(Screen) != none)
	{
		return UIRecruitSoldiers(Screen).List;
	}
	if (UIPersonnel(Screen) != none)
	{
		return UIPersonnel(Screen).m_kList;
	}
	return none;
}

// Writes into Entry the object or template that row Row of the screen's list shows
static function RowSelection(UIScreen Screen, int Row, out CoopFollow.FollowEntry Entry)
{
	local UIInventory_ListItem Item;
	local array<StateObjectReference> Units;

	switch (Screen.Class.Name)
	{
	case 'UIChooseResearch':
	case 'UIChooseProject':
		if (Row < UISimpleCommodityScreen(Screen).m_arrRefs.Length)
		{
			Entry.SelectedID = UISimpleCommodityScreen(Screen).m_arrRefs[Row].ObjectID;
		}
		break;
	case 'UIOfficerTrainingSchool':
		if (Row < UIOfficerTrainingSchool(Screen).m_arrUnlocks.Length)
		{
			Entry.SelectedTemplate = UIOfficerTrainingSchool(Screen).m_arrUnlocks[Row].DataName;
		}
		break;
	case 'UIChooseClass':
		if (Row < UIChooseClass(Screen).m_arrClasses.Length)
		{
			Entry.SelectedTemplate = UIChooseClass(Screen).m_arrClasses[Row].DataName;
		}
		break;
	case 'UIChoosePsiAbility':
		if (Row < UIChoosePsiAbility(Screen).m_arrAbilities.Length && UIChoosePsiAbility(Screen).m_arrAbilities[Row].AbilityTemplate != none)
		{
			Entry.SelectedTemplate = UIChoosePsiAbility(Screen).m_arrAbilities[Row].AbilityTemplate.DataName;
		}
		break;
	case 'UIInventory_BuildItems':
		if (Row < UIInventory_BuildItems(Screen).ListData.Length)
		{
			Entry.SelectedTemplate = UIInventory_BuildItems(Screen).ListData[Row].DataName;
		}
		break;
	case 'UIInventory_Storage':
		Item = UIInventory_ListItem(UIInventory(Screen).List.GetItem(Row));
		if (Item != none)
		{
			Entry.SelectedID = Item.ItemRef.ObjectID;
		}
		break;
	case 'UIChooseFacility':
		if (Row < UIChooseFacility(Screen).m_arrFacilities.Length)
		{
			Entry.SelectedTemplate = UIChooseFacility(Screen).m_arrFacilities[Row].DataName;
		}
		break;
	case 'UIChooseUpgrade':
		if (Row < UIChooseUpgrade(Screen).m_arrUpgrades.Length)
		{
			Entry.SelectedTemplate = UIChooseUpgrade(Screen).m_arrUpgrades[Row].DataName;
		}
		break;
	case 'UIRecruitSoldiers':
		if (Row < UIRecruitSoldiers(Screen).m_arrRecruits.Length)
		{
			Entry.SelectedID = UIRecruitSoldiers(Screen).m_arrRecruits[Row].ObjectID;
		}
		break;
	default:
		if (UIPersonnel(Screen) != none)
		{
			Units = UIPersonnel(Screen).GetCurrentData();
			if (Row < Units.Length)
			{
				Entry.SelectedID = Units[Row].ObjectID;
			}
		}
	}
}

// The row of the screen's list that shows the entry's selection; INDEX_NONE when no row does
static function int EntryRow(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	local CoopFollow.FollowEntry Row;
	local UIList List;
	local int i;

	List = ScreenList(Screen);
	if (List == none || (Entry.SelectedID == 0 && Entry.SelectedTemplate == ''))
	{
		return INDEX_NONE;
	}
	for (i = 0; i < List.ItemCount; i++)
	{
		Row.SelectedID = 0;
		Row.SelectedTemplate = '';
		RowSelection(Screen, i, Row);
		if (Row.SelectedID == Entry.SelectedID && Row.SelectedTemplate == Entry.SelectedTemplate)
		{
			return i;
		}
	}
	return INDEX_NONE;
}

// Selects the row as a click does, and scrolls it into view
static function SelectRow(UIList List, int Row, bool bForce)
{
	if (List == none || Row == INDEX_NONE)
	{
		return;
	}
	List.SetSelectedIndex(Row, bForce);
	if (List.Scrollbar != none && List.ItemCount > 1)
	{
		List.Scrollbar.SetThumbAtPercent(float(Row) / float(List.ItemCount - 1));
	}
}

// Shows tab Tab of a build items or personnel screen; false on other screens and for a tab the screen lacks
static function bool SwitchTab(UIScreen Screen, int Tab)
{
	if (UIInventory_BuildItems(Screen) != none && Tab >= 0 && Tab < eUIItemType_MAX)
	{
		UIInventory_BuildItems(Screen).SwitchTab(Tab);
		return true;
	}
	if (UIPersonnel(Screen) != none && UIPersonnel(Screen).m_arrNeededTabs.Find(Tab) != INDEX_NONE)
	{
		UIPersonnel(Screen).SwitchTab(Tab);
		return true;
	}
	return false;
}

// The objects whose change Redraw shows: XComHQ, and what the list is about. The screens with costs also show the
// resources, which are items of the HQ's inventory. UIBuildFacilities shows none: the facility grid and the resource
// bar under it redraw on their own.
static function array<int> ShownObjects(UIScreen Screen)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local array<StateObjectReference> Units;
	local StateObjectReference Ref;
	local int i;
	local array<int> IDs;

	if (UIBuildFacilities(Screen) != none)
	{
		return IDs;
	}
	XComHQ = `XCOMHQ;
	IDs.AddItem(XComHQ.ObjectID);
	switch (Screen.Class.Name)
	{
	case 'UIChooseClass':
		IDs.AddItem(UIChooseClass(Screen).m_UnitRef.ObjectID);
		return IDs;
	case 'UIChoosePsiAbility':
		IDs.AddItem(UIChoosePsiAbility(Screen).m_UnitRef.ObjectID);
		return IDs;
	case 'UIChooseResearch':
	case 'UIChooseProject':
		for (i = 0; i < UISimpleCommodityScreen(Screen).m_arrRefs.Length; i++)
		{
			IDs.AddItem(UISimpleCommodityScreen(Screen).m_arrRefs[i].ObjectID);
		}
		break;
	case 'UIOfficerTrainingSchool':
		IDs.AddItem(UIOfficerTrainingSchool(Screen).FacilityRef.ObjectID);
		break;
	case 'UIChooseFacility':
		IDs.AddItem(UIChooseFacility(Screen).m_RoomRef.ObjectID);
		break;
	case 'UIChooseUpgrade':
		IDs.AddItem(UIChooseUpgrade(Screen).m_FacilityRef.ObjectID);
		break;
	case 'UIRecruitSoldiers':
		IDs.AddItem(class'UIUtilities_Strategy'.static.GetResistanceHQ().ObjectID);
		for (i = 0; i < UIRecruitSoldiers(Screen).m_arrRecruits.Length; i++)
		{
			IDs.AddItem(UIRecruitSoldiers(Screen).m_arrRecruits[i].ObjectID);
		}
		break;
	case 'UIInventory_BuildItems':
	case 'UIInventory_Storage':
		break;
	default:
		Units = UIPersonnel(Screen).GetCurrentData();
		foreach Units(Ref)
		{
			IDs.AddItem(Ref.ObjectID);
		}
		return IDs;
	}
	foreach XComHQ.Inventory(Ref)
	{
		IDs.AddItem(Ref.ObjectID);
	}
	return IDs;
}

// The first soldier of the class; 'Rookie' for a soldier who has not been promoted
static function XComGameState_Unit SoldierOfClass(XComGameState_HeadquartersXCom XComHQ, name ClassName)
{
	local array<XComGameState_Unit> Soldiers;
	local XComGameState_Unit Unit;

	Soldiers = XComHQ.GetSoldiers();
	foreach Soldiers(Unit)
	{
		if (Unit.GetSoldierClassTemplateName() == ClassName)
		{
			return Unit;
		}
	}
	return none;
}

defaultproperties
{
	DroppedChanges(0)="Open Choose Research Event"
	DroppedChanges(1)="Open Build Items Event"
	DroppedChanges(2)="Trigger Event: Choose Facility"

	MirroredClasses(0)="UIChooseResearch"
	MirroredClasses(1)="UIChooseProject"
	MirroredClasses(2)="UIOfficerTrainingSchool"
	MirroredClasses(3)="UIChooseClass"
	MirroredClasses(4)="UIChoosePsiAbility"
	MirroredClasses(5)="UIInventory_BuildItems"
	MirroredClasses(6)="UIBuildFacilities"
	MirroredClasses(7)="UIChooseFacility"
	MirroredClasses(8)="UIChooseUpgrade"
	MirroredClasses(9)="UIInventory_Storage"
	MirroredClasses(10)="UIRecruitSoldiers"
	MirroredClasses(11)="UIPersonnel"
	MirroredClasses(12)="UIPersonnel_Armory"
	MirroredClasses(13)="UIPersonnel_BarMemorial"
	MirroredClasses(14)="UIPersonnel_LivingQuarters"
	MirroredClasses(15)="UIPersonnel_TrainingCenter"
}
