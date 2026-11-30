// Early in a campaign the follower does not open the Power Core: UIFacility_Powercore.OnRemoved writes "Trigger
// attention for Storage" while Engineering has had no visit, no Laboratory exists and Engineering does not need
// attention. Once the holder has visited Engineering, the follower opens it. The facility lookup goes through the
// game's templates, so this test runs with them (CoopTemplateTests).
// Break: OpenRefusal does not check the Power Core's close.
class CoopTest_RoomPowerCoreFlagsEngineering extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Submit(Frame);
	Expect(class'CoopFollowRooms'.static.OpenRefusal('UIFacility_Powercore') != "",
		"the Power Core opened while its close would flag Engineering");

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).bHasVisitedEngineering = true;
	Submit(Frame);
	ExpectStr("the refusal once Engineering has had a visit", class'CoopFollowRooms'.static.OpenRefusal('UIFacility_Powercore'), "");
}
