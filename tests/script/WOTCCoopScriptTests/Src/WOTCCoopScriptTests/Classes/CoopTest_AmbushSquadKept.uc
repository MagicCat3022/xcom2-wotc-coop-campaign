// On the host, the squad of a Chosen ambush goes through as XComGameState_MissionSiteChosenAmbush.SelectSquad sets it,
// each soldier in the slot SelectSquad gave them, whoever owns the soldier (CoopSquadRules.CheckAndClaim). That squad
// is the covert action's filled soldier slots in slot order, up to the mission's squad size (IsAmbushSquad: the
// staff slot templates and GetMaxSoldiersAllowedOnMission, which reads the sitrep template manager, so this test runs
// with the game's templates, CoopTemplateTests). The covert action has CovertAction_GatherSupplies' slots: the
// guest's soldier in the first soldier slot, the host's in the second, and an engineer in the optional engineer slot,
// which SelectSquad leaves out.
// Break: CheckAndClaim applies the slot rule to the ambush squad (d8d676f reverted: the guest's soldier sits in the
// host's squad slot 0 and is undone), or IsAmbushSquad counts the engineer slot as a soldier slot.
class CoopTest_AmbushSquadKept extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ, NewHQ;
	local XComGameState_CovertAction Action;
	local XComGameState_MissionSiteChosenAmbush Ambush;
	local XComGameState_Unit GuestSoldier, HostSoldier, Engineer;
	local array<XComGameState> Pending;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_CoopCampaign');
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_CovertAction');
	StartInPlay(class'XComGameState_StaffSlot');
	StartInPlay(class'XComGameState_MissionSiteChosenAmbush');
	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	GuestSoldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	HostSoldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Engineer = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Action = XComGameState_CovertAction(Frame.CreateNewStateObject(class'XComGameState_CovertAction'));
	AddStaffSlot(Frame, Action, 'CovertActionSoldierStaffSlot', GuestSoldier);
	AddStaffSlot(Frame, Action, 'CovertActionSoldierStaffSlot', HostSoldier);
	AddStaffSlot(Frame, Action, 'CovertActionEngineerStaffSlot', Engineer);
	Ambush = XComGameState_MissionSiteChosenAmbush(Frame.CreateNewStateObject(class'XComGameState_MissionSiteChosenAmbush'));
	Ambush.CovertActionRef = Action.GetReference();
	Submit(Frame);

	Frame = NewFrame();
	NewHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	NewHQ.Squad.Length = 0;
	NewHQ.Squad.AddItem(GuestSoldier.GetReference());
	NewHQ.Squad.AddItem(HostSoldier.GetReference());
	Pending.AddItem(Frame);
	ExpectInt("undone placements", class'CoopSquadRules'.static.CheckAndClaim(Pending), 0);
	ExpectInt("the unit in squad slot 0", SquadSlotUnit(Frame, 0), GuestSoldier.ObjectID);
	ExpectInt("the unit in squad slot 1", SquadSlotUnit(Frame, 1), HostSoldier.ObjectID);
}

// A staff slot of the covert action, of the game's staff slot template TemplateName, with Unit in it
static function AddStaffSlot(XComGameState Frame, XComGameState_CovertAction Action, name TemplateName, XComGameState_Unit Unit)
{
	local X2StaffSlotTemplate Template;
	local XComGameState_StaffSlot Slot;
	local XComGameState_CovertAction.CovertActionStaffSlot ActionSlot;

	Template = X2StaffSlotTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(TemplateName));
	Slot = Template.CreateInstanceFromTemplate(Frame);
	Slot.CovertAction = Action.GetReference();
	Slot.AssignedStaff.UnitRef = Unit.GetReference();
	ActionSlot.StaffSlotRef = Slot.GetReference();
	Action.StaffSlots.AddItem(ActionSlot);
}

// Sets bInPlay in the default object of StateClass. Script holds the defaults of a native class as const, so the
// default object is looked up by its path.
static function StartInPlay(class<XComGameState_BaseObject> StateClass)
{
	XComGameState_BaseObject(FindObject(PathName(StateClass.Outer) $ ".Default__" $ StateClass.Name, StateClass)).bInPlay = true;
}
