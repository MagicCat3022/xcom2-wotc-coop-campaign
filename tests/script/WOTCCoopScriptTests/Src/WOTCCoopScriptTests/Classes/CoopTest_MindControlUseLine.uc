// The @mcwatch line (CoopTacticalSteps.OwnedUseLine) names an ability a soldier with an owner uses while a mind control
// holds it on the aliens' side, with the soldier's group and the side whose turn it is; tests/test_tactical.py
// test_mindcontrol_guest reads it to see the soldier act in the aliens' turn as a member of the Sectoid's pod. The line
// is empty for a soldier on the XCom side and for an alien, whose abilities the watch leaves out.
// The control is the one of CoopTest_MindControlJoinsControllerGroup (the frame X2Effect_MindControl.OnEffectAdded
// makes, with the move of X2EventListener_CoopCampaign.JoinControllerGroup), so the test runs with the game's templates
// (CoopTemplateTests).
// Break: the watch logs the soldiers' own abilities or the aliens', misses the controlled soldier, or names a group or
// side the soldier is not in.
class CoopTest_MindControlUseLine extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Soldier, Sectoid;
	local XComGameState_AIGroup Pod;
	local XComGameState_AIPlayerData AIData;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_AIGroup');
	StartInPlay(class'XComGameState_AIPlayerData');
	StartInPlay(class'XComGameState_CoopCampaign');
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_CoopCampaign');
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Soldier.SetControllingPlayer(XCom.GetReference());
	Sectoid = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Sectoid.SetControllingPlayer(Aliens.GetReference());
	class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, Soldier);
	Pod = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_Alien, Sectoid);
	AIData = XComGameState_AIPlayerData(Frame.CreateNewStateObject(class'XComGameState_AIPlayerData'));
	AIData.Init(Aliens.ObjectID, Frame);
	Submit(Frame);

	ExpectStr("the line of the soldier on the XCom side", UseLine(Soldier, 'StandardShot', eTeam_XCom), "");
	ExpectStr("the line of the Sectoid", UseLine(Sectoid, 'PsiMindControl', eTeam_XCom), "");
	Expect(class'CoopTest_MindControlJoinsControllerGroup'.static.MindControl(Soldier, Sectoid, Aliens, false),
		"the listener moved nothing in a co-op mission");
	ExpectStr("the line of the controlled soldier", UseLine(Soldier, 'StandardShot', eTeam_Alien),
		"mcwatch: unit=" $ Soldier.ObjectID @ "used StandardShot owner=" $ class'XComGameState_CoopCampaign'.const.SLOT_GUEST
		@ "team=eTeam_Alien group=" $ Pod.ObjectID @ "groupTeam=eTeam_Alien turn=eTeam_Alien");
	ExpectStr("the line of the Sectoid in the aliens' turn", UseLine(Sectoid, 'PsiMindControl', eTeam_Alien), "");
}

// The @mcwatch line of Unit using AbilityName in TurnTeam's turn
static function string UseLine(XComGameState_Unit Unit, name AbilityName, ETeam TurnTeam)
{
	local XComGameStateContext_Ability Context;

	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.SourceObject = Unit.GetReference();
	Context.InputContext.AbilityTemplateName = AbilityName;
	return class'CoopTacticalSteps'.static.OwnedUseLine(Context, TurnTeam);
}
