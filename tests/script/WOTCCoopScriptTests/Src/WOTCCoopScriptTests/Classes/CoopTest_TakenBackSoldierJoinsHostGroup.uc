// Per-player turns: a soldier the host took back from a guest during a mission (CoopMissionAssign) leaves the guest's
// group for the host's at the next XCom turn's regroup, and the guest's own soldier stays. Left in the guest's group,
// the host's soldier acted in the guest's turn, moved by the guest's game.
// In the commandlet this test ends with the template managers' assert (AddUnitToGroup in a later frame), so it runs
// with the game's templates (CoopTemplateTests).
// Break: CoopTactical.RegroupOwnedUnits skips the soldiers the host owns.
class CoopTest_TakenBackSoldierJoinsHostGroup extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom;
	local XComGameState_Unit HostSoldier, GuestSoldier, TakenBack;
	local XComGameState_AIGroup HostGroup, GuestGroup;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_AIGroup');
	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	HostSoldier = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Ann");
	HostSoldier.SetControllingPlayer(XCom.GetReference());
	GuestSoldier = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST, "Bob");
	GuestSoldier.SetControllingPlayer(XCom.GetReference());
	TakenBack = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Cid");
	TakenBack.SetControllingPlayer(XCom.GetReference());
	HostGroup = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, HostSoldier);
	HostGroup.InitiativePriority = 10;
	GuestGroup = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, GuestSoldier);
	GuestGroup.InitiativePriority = 11;
	GuestGroup.AddUnitToGroup(TakenBack.ObjectID, Frame);
	Submit(Frame);

	Frame = NewFrame();
	ExpectInt("soldiers the regroup moved", class'CoopTactical'.static.RegroupOwnedUnits(Frame), 1);
	Submit(Frame);
	ExpectInts("the host's group", class'CoopTest_MindControlJoinsControllerGroup'.static.Members(HostGroup), Ints(HostSoldier.ObjectID, TakenBack.ObjectID));
	ExpectInts("the guest's group", class'CoopTest_MindControlJoinsControllerGroup'.static.Members(GuestGroup), Ints(GuestSoldier.ObjectID));
}
