// A robot that Bob hacked goes back to the aliens with his slot when the hack ends. Ann's later hack makes it hers. A
// soldier of Bob's that the same frame frees from the aliens' mind control stays his.
// In the commandlet this test ends with the template managers' assert, so it runs with the game's templates
// (CoopTemplateTests).
// Break: CoopOwnership.InheritOwners passes over every unit that has an owner.
class CoopTest_HackedUnitTakesNewOwner extends CoopScriptTest;

function Run()
{
	local XComGameState Frame, Owners;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Ann, Mec, Cal;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Ann = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Ann.SetControllingPlayer(XCom.GetReference());
	// the game's template: IsSoldier looks a unit's template up again in a later frame
	Mec = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvMEC_M1')));
	class'CoopOwnership'.static.SetOwner(Mec, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Mec.SetControllingPlayer(Aliens.GetReference());
	Cal = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST, "Cal");
	Cal.SetControllingPlayer(Aliens.GetReference());
	Submit(Frame);

	Frame = NewFrame();
	ChangeUnit(Frame, Mec).SetControllingPlayer(XCom.GetReference());
	ChangeUnit(Frame, Cal).SetControllingPlayer(XCom.GetReference());
	ChangeUnit(Frame, Ann);
	Submit(Frame);

	Owners = NewFrame();
	ExpectInt("the units that go to Ann's owner", class'CoopOwnership'.static.InheritOwners(Frame, Ann.ObjectID, Owners), 1);
	Submit(Owners);
	ExpectInt("the robot's owner", OwnerNow(Mec.ObjectID), class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	ExpectInt("the freed soldier's owner", OwnerNow(Cal.ObjectID), class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
}
