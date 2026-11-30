// The follower opens the Training Center only once its intro popup is seen: before that, the room's InitScreen writes
// "Training Center Intro alert seen" and queues the popup (XComHQPresentationLayer.UITrainingCenterIntro).
// Break: OpenRefusal does not check XComHQ.bHasSeenTrainingCenterIntroPopup for UIFacility_TrainingCenter.
class CoopTest_RoomTrainingCenterAfterIntro extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Submit(Frame);
	Expect(class'CoopFollowRooms'.static.OpenRefusal('UIFacility_TrainingCenter') != "", "the Training Center opened before its intro popup was seen");

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).bHasSeenTrainingCenterIntroPopup = true;
	Submit(Frame);
	ExpectStr("the refusal once the intro popup is seen", class'CoopFollowRooms'.static.OpenRefusal('UIFacility_TrainingCenter'), "");
}
