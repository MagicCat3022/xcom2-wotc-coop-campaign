// The follower opens the Psi Lab only once its intro popup is seen: before that, the room's InitScreen writes
// "Psi Lab Intro alert seen" and queues the popup (XComHQPresentationLayer.UIPsiLabIntro).
// Break: OpenRefusal does not check XComHQ.bHasSeenPsiLabIntroPopup for UIFacility_PsiLab.
class CoopTest_RoomPsiLabAfterIntro extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Submit(Frame);
	Expect(class'CoopFollowRooms'.static.OpenRefusal('UIFacility_PsiLab') != "", "the Psi Lab opened before its intro popup was seen");

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).bHasSeenPsiLabIntroPopup = true;
	Submit(Frame);
	ExpectStr("the refusal once the intro popup is seen", class'CoopFollowRooms'.static.OpenRefusal('UIFacility_PsiLab'), "");
}
