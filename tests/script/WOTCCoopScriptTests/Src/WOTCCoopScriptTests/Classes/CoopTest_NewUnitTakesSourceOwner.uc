// The units an ability makes XCom units without an owner go to the owner of the ability's user: a unit it creates (the
// Templar's Ghost) and an alien it takes control of. A unit that was an XCom unit before (a VIP) keeps no owner.
// In the commandlet this test ends with the template managers' assert, so it runs with the game's templates
// (CoopTemplateTests).
// Break: CoopOwnership.InheritOwners passes over the units that the ability's frame creates.
class CoopTest_NewUnitTakesSourceOwner extends CoopScriptTest;

function Run()
{
	local XComGameState Frame, Owners;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit Templar, Alien, Vip, Ghost;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Player');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Templar = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Templar.SetControllingPlayer(XCom.GetReference());
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Alien.SetControllingPlayer(Aliens.GetReference());
	Vip = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Vip.SetControllingPlayer(XCom.GetReference());
	Submit(Frame);

	Frame = NewFrame();
	Ghost = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Ghost.SetControllingPlayer(XCom.GetReference());
	Alien = XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Alien.ObjectID));
	Alien.SetControllingPlayer(XCom.GetReference());
	Frame.ModifyStateObject(class'XComGameState_Unit', Vip.ObjectID);
	Frame.ModifyStateObject(class'XComGameState_Unit', Templar.ObjectID);
	Submit(Frame);

	Owners = NewFrame();
	ExpectInt("the units that go to the Templar's owner", class'CoopOwnership'.static.InheritOwners(Frame, Templar.ObjectID, Owners), 2);
	Submit(Owners);
	ExpectInt("the Ghost's owner", OwnerNow(Ghost.ObjectID), class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	ExpectInt("the controlled alien's owner", OwnerNow(Alien.ObjectID), class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	ExpectInt("the VIP's owner", OwnerNow(Vip.ObjectID), class'CoopOwnership'.const.NO_OWNER);
}

static function int OwnerNow(int UnitID)
{
	return class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)));
}
