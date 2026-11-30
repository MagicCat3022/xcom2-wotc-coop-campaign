//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowRooms.uc
//  PURPOSE: The Avenger's facility rooms (the UIFacility screens Handles names) for follow mode (CoopFollowScreens).
//           Entry: ObjectID = the room's facility; Tab = the staff slot whose personnel list is open, counted over the
//           room's visible staff slots from the left (-1: none); the other fields stay unset.
//           The follower pushes the room screen itself, as XComHQPresentationLayer.UIFacility does: the room click
//           (UIUtilities_Strategy.SelectFacility) also writes "Unmark needs attention" and "Entered Facility". A
//           room's InitScreen writes a few frames on an open; CoopStrategyRuleset drops them during the push
//           (DropsFrame). Rooms whose open shows popups that write, or whose close writes, do not open (OpenRefusal).
//           The follower takes the room off the stack without UIFacility.CloseScreen, which writes "Exited Facility".
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopFollowRooms extends Object config(CoopCampaign);

var config bool bPushing;   // true while Open pushes a room screen

// Holder: the entry of a room screen.
static function bool Read(UIScreen Screen, out CoopFollow.FollowEntry Entry)
{
	local UIFacility Room;

	Room = UIFacility(Screen);
	if (Room == none || !Handles(Screen.Class.Name))
	{
		return false;
	}
	Entry = class'CoopFollow'.static.NewEntry(Screen.Class.Name);
	Entry.ObjectID = Room.FacilityRef.ObjectID;
	Entry.Tab = OpenStaffList(Room);
	return true;
}

// The room screens: the UIFacilityClass of each facility template, and DLC_2's Hangar room. UIFacility_Infirmary is
// left out: no facility uses it.
static function bool Handles(name ScreenClass)
{
	switch (ScreenClass)
	{
	case 'UIFacility_Academy':
	case 'UIFacility_AdvancedWarfareCenter':
	case 'UIFacility_Armory':
	case 'UIFacility_BarMemorial':
	case 'UIFacility_CIC':
	case 'UIFacility_CovertActions':
	case 'UIFacility_HuntersLodge':
	case 'UIFacility_Labs':
	case 'UIFacility_LivingQuarters':
	case 'UIFacility_PowerGenerator':
	case 'UIFacility_Powercore':
	case 'UIFacility_ProvingGround':
	case 'UIFacility_PsiLab':
	case 'UIFacility_ResistanceComms':
	case 'UIFacility_ShadowChamber':
	case 'UIFacility_Storage':
	case 'UIFacility_TrainingCenter':
	case 'UIFacility_UFODefense':
	case 'UIFacility_Workshop':
		return true;
	}
	return false;
}

// Follower: pushes the room of Entry's facility. Opening the room moves the camera to it
// (XComHQPresentationLayer.LoadUIScreen).
static function UIScreen Open(const out CoopFollow.FollowEntry Entry)
{
	local XComHQPresentationLayer Pres;
	local XComGameState_FacilityXCom Facility;
	local class<UIFacility> RoomClass;
	local UIFacility Room;
	local string Refusal;

	Pres = `HQPRES;
	Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Entry.ObjectID));
	if (Pres == none || Facility == none)
	{
		return none;
	}
	RoomClass = Facility.GetMyTemplate().UIFacilityClass;
	if (RoomClass == none || RoomClass.Name != Entry.ScreenClass || Pres.ScreenStack.IsInStack(RoomClass))
	{
		return none;
	}
	Refusal = OpenRefusal(Entry.ScreenClass);
	if (Refusal != "")
	{
		`log("follow: room" @ Entry.ScreenClass @ "not opened:" @ Refusal,, 'CoopFollow');
		return none;
	}
	Room = Pres.Spawn(RoomClass, Pres);
	Room.FacilityRef = Facility.GetReference();
	default.bPushing = true;
	Pres.ScreenStack.Push(Room);
	default.bPushing = false;
	Select(Room, Entry);
	return Room;
}

// Follower: opens or closes the personnel list of Entry's staff slot.
static function bool Select(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	local UIFacility Room;
	local UIStaffContainer Slots;

	Room = UIFacility(Screen);
	if (Room == none || Room.FacilityRef.ObjectID != Entry.ObjectID)
	{
		return false;
	}
	Slots = Room.m_kStaffSlotContainer;
	if (Slots == none)
	{
		return true;
	}
	if (Entry.Tab >= 0 && Entry.Tab < Slots.StaffSlots.Length)
	{
		// the container's list, not the slot's own ShowDropDown: on a filled training slot that one asks to stop
		// the training (UIFacility_AcademySlot...)
		Slots.ShowDropDown(Slots.StaffSlots[Entry.Tab]);
	}
	else if (Slots.m_kPersonnelDropDown != none)
	{
		Slots.m_kPersonnelDropDown.Hide();
	}
	return true;
}

// Follower: shows the room's staff slots, upgrades and projects again when a merge changed one of them. A room under
// another screen shows them again when it gets the focus back (UIFacility.OnReceiveFocus).
static function Redraw(UIScreen Screen, const out CoopFollow.FollowEntry Entry, const out array<int> Changed)
{
	local UIFacility Room;
	local UIStaffContainer Slots;
	local array<int> Shown;
	local int OpenList, ID;
	local string IDs;

	Room = UIFacility(Screen);
	if (Room == none || !Room.Movie.Stack.IsTopScreen(Room))
	{
		return;
	}
	Shown = ShownChanges(Room, Changed);
	if (Shown.Length == 0)
	{
		return;
	}
	Slots = Room.m_kStaffSlotContainer;
	OpenList = OpenStaffList(Room);
	// a pick in the list staffs its slot and closes the list (UIPersonnel_DropDown.OnStaffSelected)
	if (OpenList >= 0 && Shown.Find(Slots.StaffSlots[OpenList].StaffSlotRef.ObjectID) != INDEX_NONE)
	{
		Slots.m_kPersonnelDropDown.Hide();
	}
	Room.RealizeNavHelp();
	Room.RealizeStaffSlots();
	if (UIFacility_Powercore(Room) != none)
	{
		UIFacility_Powercore(Room).UpdateData();
	}
	else if (UIFacility_ShadowChamber(Room) != none)
	{
		UIFacility_ShadowChamber(Room).UpdateData();
	}
	else if (UIFacility_ProvingGround(Room) != none)
	{
		UIFacility_ProvingGround(Room).UpdateBuildQueue();
		UIFacility_ProvingGround(Room).UpdateBuildProgress();
	}
	else if (UIFacility_CovertActions(Room) != none)
	{
		UIFacility_CovertActions(Room).UpdateData();
	}
	else if (UIFacility_Storage(Room) != none)
	{
		UIFacility_Storage(Room).BuildScreen();
	}
	if (Slots != none && Slots.m_kPersonnelDropDown != none && Slots.m_kPersonnelDropDown.bIsVisible)
	{
		Slots.m_kPersonnelDropDown.RefreshData();
	}
	foreach Shown(ID)
	{
		IDs $= (IDs == "" ? "" : ",") $ ID;
	}
	`log("follow: redraw" @ Room.Class.Name @ "objects=" $ IDs,, 'CoopFollow');
}

// Follower: takes the room off the stack. The screen below gets the focus; the base view (UIFacilityGrid) moves the
// camera back to the whole Avenger.
static function Close(UIScreen Screen)
{
	local UINarrativeMgr Narrative;
	local bool bWasPaused;

	// The Power Core's and Engineering's OnRemoved play a musing of Tygan or Shen, which writes "Update Played VO"
	// (XGBaseAmbientVOMgr.TriggerVOEvent); it plays only while narratives are not paused (IsAmbientVOAllowed).
	Narrative = Screen.Movie.Pres.m_kNarrativeUIMgr;
	bWasPaused = Narrative.bPaused;
	Narrative.bPaused = true;
	Screen.Movie.Stack.Pop(Screen);
	Narrative.bPaused = bWasPaused;
	if (UIFacility_Armory(Screen) != none)
	{
		// the Armory room hides its staff while it is open (UIFacility_Armory.InitScreen, LeaveArmory)
		`XCOMGRI.DoRemoteEvent('CIN_UnhideArmoryStaff');
	}
}

// Holder harness steps: "fopen room <FacilityTemplateName>" opens the room as a click on it does;
// "fselect <n>" opens the personnel list of staff slot n of the room on top, as a click on that slot does, without
// staffing it; "fselect -1" closes the list.
static function bool Drive(string Cmd)
{
	local array<string> Parts;
	local UIFacility Room;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length >= 2 && Parts[0] ~= "fopen" && Parts[1] ~= "room")
	{
		DriveOpen(Cmd, Parts.Length > 2 ? name(Parts[2]) : '');
		return true;
	}
	if (Parts.Length >= 2 && Parts[0] ~= "fselect")
	{
		Room = UIFacility(`SCREENSTACK.GetCurrentScreen());
		if (Room == none || !Handles(Room.Class.Name))
		{
			return false;
		}
		DriveSelect(Cmd, Room, int(Parts[1]));
		return true;
	}
	return false;
}

static function DriveOpen(string Cmd, name TemplateName)
{
	local XComGameState_FacilityXCom Facility;
	local UIScreen OpenRoom;

	Facility = `XCOMHQ.GetFacilityByName(TemplateName);
	if (Facility == none)
	{
		`log("fdrive:" @ Cmd @ "failed: no facility" @ TemplateName,, 'CoopFollow');
		return;
	}
	if (Facility.GetMyTemplate().UIFacilityClass == none)
	{
		`log("fdrive:" @ Cmd @ "failed:" @ TemplateName @ "has no room screen",, 'CoopFollow');
		return;
	}
	OpenRoom = `SCREENSTACK.GetFirstInstanceOf(class'UIFacility');
	if (OpenRoom != none)
	{
		`log("fdrive:" @ Cmd @ "failed:" @ OpenRoom.Class.Name @ "is open",, 'CoopFollow');
		return;
	}
	// the click on a room in the Avenger (UIFacilityGrid_FacilityOverlay.OnConfirm)
	class'UIUtilities_Strategy'.static.SelectFacility(Facility.GetReference());
	`log("fdrive:" @ Cmd @ "top=" $ `SCREENSTACK.GetCurrentScreen().Class.Name,, 'CoopFollow');
}

static function DriveSelect(string Cmd, UIFacility Room, int Index)
{
	local UIStaffContainer Slots;
	local XComGameState_StaffSlot SlotState;

	Slots = Room.m_kStaffSlotContainer;
	if (Index < 0)
	{
		if (Slots != none && Slots.m_kPersonnelDropDown != none)
		{
			Slots.m_kPersonnelDropDown.Hide();
		}
	}
	else if (Slots == none || Index >= Slots.StaffSlots.Length)
	{
		`log("fdrive:" @ Cmd @ "failed: the room shows" @ (Slots == none ? 0 : Slots.StaffSlots.Length) @ "staff slots",, 'CoopFollow');
		return;
	}
	else
	{
		SlotState = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Slots.StaffSlots[Index].StaffSlotRef.ObjectID));
		if (SlotState.IsLocked())
		{
			// its click opens the facility upgrade screen (UIStaffSlot.HandleClick)
			`log("fdrive:" @ Cmd @ "failed: staff slot" @ Index @ "is locked",, 'CoopFollow');
			return;
		}
		if (SlotState.IsSlotFilled() && Slots.StaffSlots[Index].Class != class'UIFacility_StaffSlot')
		{
			// a filled training slot asks to stop the training instead (UIFacility_AcademySlot.ShowDropDown...)
			`log("fdrive:" @ Cmd @ "failed: staff slot" @ Index @ "asks to stop its project",, 'CoopFollow');
			return;
		}
		Slots.StaffSlots[Index].ShowDropDown();
	}
	`log("fdrive:" @ Cmd @ "top=" $ Room.Class.Name,, 'CoopFollow');
}

// The staff slot (index in the room's StaffSlots) whose personnel list is open; -1 when none is, or while a screen
// above the room hides the room's staff slots (UIFacility.OnLoseFocus).
static function int OpenStaffList(UIFacility Room)
{
	local UIStaffContainer Slots;
	local int i;

	Slots = Room.m_kStaffSlotContainer;
	if (Slots == none || !Slots.bIsVisible || Slots.m_kPersonnelDropDown == none || !Slots.m_kPersonnelDropDown.bIsVisible)
	{
		return -1;
	}
	for (i = 0; i < Slots.StaffSlots.Length; i++)
	{
		if (Slots.StaffSlots[i].StaffSlotRef.ObjectID == Slots.m_kPersonnelDropDown.SlotRef.ObjectID)
		{
			return i;
		}
	}
	return -1;
}

// The objects of Changed the room shows: its facility, its staff slots and their staff, XComHQ (staff counts, current
// projects), HQ projects (research, Proving Ground and Shadow Chamber progress) and covert actions (the Resistance
// Ring).
static function array<int> ShownChanges(UIFacility Room, const out array<int> Changed)
{
	local XComGameStateHistory History;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot SlotState;
	local XComGameState_BaseObject Other;
	local array<int> Shown;
	local int ID, i;
	local bool bShown;

	History = `XCOMHISTORY;
	Facility = Room.GetFacility();
	foreach Changed(ID)
	{
		bShown = ID == Room.FacilityRef.ObjectID || ID == `XCOMHQ.ObjectID;
		for (i = 0; !bShown && Facility != none && i < Facility.StaffSlots.Length; i++)
		{
			SlotState = Facility.GetStaffSlot(i);
			bShown = ID == Facility.StaffSlots[i].ObjectID || (SlotState != none && ID == SlotState.AssignedStaff.UnitRef.ObjectID);
		}
		if (!bShown)
		{
			Other = History.GetGameStateForObjectID(ID);
			bShown = XComGameState_HeadquartersProject(Other) != none || XComGameState_CovertAction(Other) != none;
		}
		if (bShown)
		{
			Shown.AddItem(ID);
		}
	}
	return Shown;
}

// Why the room cannot open now without writes ("" when it can): its open would show popups that write (research
// reports, intro popups), or its close would write. The holder's own visit writes the flags that end each of these
// states, and the follower opens a room only once the holder's frames have arrived.
static function string OpenRefusal(name ScreenClass)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom Storage;
	local array<name> NoDelayedTechs;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	switch (ScreenClass)
	{
	case 'UIFacility_Powercore':
		if (UnseenReport(XComHQ, false, false, class'UIFacility_Powercore'.default.DelayResearchReportTechs))
		{
			return "a research report is unseen";
		}
		// UIFacility_Powercore.OnRemoved writes "Trigger attention for Storage"
		Storage = XComHQ.GetFacilityByName('Storage');
		if (!XComHQ.bHasVisitedEngineering && !XComHQ.HasFacilityByName('Laboratory') && (Storage == none || !Storage.NeedsAttention()))
		{
			return "its close would flag Engineering";
		}
		break;
	case 'UIFacility_ShadowChamber':
		if (UnseenReport(XComHQ, true, false, class'UIFacility_ShadowChamber'.default.DelayResearchReportTechs))
		{
			return "a Shadow Chamber report is unseen";
		}
		break;
	case 'UIFacility_ProvingGround':
		if (UnseenReport(XComHQ, false, true, NoDelayedTechs))
		{
			return "a Proving Ground report is unseen";
		}
		break;
	case 'UIFacility_PsiLab':
		if (!XComHQ.bHasSeenPsiLabIntroPopup)
		{
			return "its intro popup is unseen";
		}
		break;
	case 'UIFacility_TrainingCenter':
		if (!XComHQ.bHasSeenTrainingCenterIntroPopup)
		{
			return "its intro popup is unseen";
		}
		break;
	case 'UIFacility_AdvancedWarfareCenter':
		if (!XComHQ.bHasSeenInfirmaryIntroPopup)
		{
			return "its intro popup is unseen";
		}
		break;
	}
	return "";
}

// True when a finished research of the room's kind (Shadow Chamber project, Proving Ground project or neither) has an
// unseen report that the room does not delay: the room's open then shows the report popups, which write
// (NeedResearchReportPopup of UIFacility_Powercore, UIFacility_ShadowChamber and UIFacility_ProvingGround).
static function bool UnseenReport(XComGameState_HeadquartersXCom XComHQ, bool bShadowProject, bool bProvingGround, array<name> DelayedTechs)
{
	local XComGameState_Tech Tech;
	local StateObjectReference TechRef;

	foreach XComHQ.TechsResearched(TechRef)
	{
		Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(TechRef.ObjectID));
		if (Tech != none && !Tech.bSeenResearchCompleteScreen && Tech.GetMyTemplate().bShadowProject == bShadowProject
			&& Tech.GetMyTemplate().bProvingGround == bProvingGround && DelayedTechs.Find(Tech.GetMyTemplateName()) == INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}

// CoopStrategyRuleset, for a player without control: true while Open pushes a room and every frame of NewStates is
// one a room's InitScreen writes on an open (IsOpenFrame).
static function bool DropsFrame(array<XComGameState> NewStates)
{
	local XComGameState NewState;
	local XComGameStateContext_ChangeContainer Context;

	if (!default.bPushing || NewStates.Length == 0)
	{
		return false;
	}
	foreach NewStates(NewState)
	{
		Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
		if (Context == none || !IsOpenFrame(Context.ChangeInfo))
		{
			return false;
		}
	}
	return true;
}

// The frames room screens write in InitScreen, by ChangeInfo. A first-visit frame only sets the flag the holder's
// visit sets too. The other frames only trigger an event whose listeners are objectives' narrative moments and
// completion, which run when the frame is submitted (ELD_OnStateSubmitted, X2StrategyElement_DefaultObjectives), so a
// dropped frame leaves nothing behind.
static function bool IsOpenFrame(string ChangeInfo)
{
	switch (ChangeInfo)
	{
	case "First visit to Labs":                   // UIFacility_Powercore
	case "Research In Progress Event":            // UIFacility_Powercore: 'ResearchInProgress'
	case "Trigger Event: Tygan Greeting":         // UIFacility_Powercore: 'TyganGreeting'
	case "First Visit to Storage":                // UIFacility_Storage
	case "Trigger Event: Shen Greeting":          // UIFacility_Storage: 'ShenGreeting'
	case "Trigger Event: Avatar Autopsy Ready":   // UIFacility_ShadowChamber: 'AvatarAutopsyReady'
		return true;
	}
	return false;
}
