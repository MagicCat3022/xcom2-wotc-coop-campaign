// The follower opens the Infirmary only once its intro popup is seen: before that, the room's InitScreen writes
// "Infirmary Intro alert seen" and queues the popup (XComHQPresentationLayer.UIInfirmaryIntro).
// Break: OpenRefusal does not check XComHQ.bHasSeenInfirmaryIntroPopup for UIFacility_AdvancedWarfareCenter.
class CoopTest_RoomInfirmaryAfterIntro extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Submit(Frame);
	Expect(class'CoopFollowRooms'.static.OpenRefusal('UIFacility_AdvancedWarfareCenter') != "", "the Infirmary opened before its intro popup was seen");

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).bHasSeenInfirmaryIntroPopup = true;
	Submit(Frame);
	ExpectStr("the refusal once the intro popup is seen", class'CoopFollowRooms'.static.OpenRefusal('UIFacility_AdvancedWarfareCenter'), "");
}
