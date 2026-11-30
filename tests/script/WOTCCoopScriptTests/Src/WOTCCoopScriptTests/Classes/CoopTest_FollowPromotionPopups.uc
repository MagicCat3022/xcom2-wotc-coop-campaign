// A follower does not open or redraw the promotion screen while its PopulateData would write a frame
// (CoopFollowArmory.PromotionWrites): for a soldier whose new class popup is pending (UIClassEarned queues the popup in
// a frame) or who has an unlocked AWC ability whose popup was never shown (ShowAWCDialog flags it in a frame).
// Break: PromotionWrites leaves out the class popup or the AWC popup, or reports a write for a soldier with neither.
class CoopTest_FollowPromotionPopups extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Unit = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Submit(Frame);
	Expect(!class'CoopFollowArmory'.static.PromotionWrites('UIArmory_Promotion', Unit, XComHQ),
		"the promotion screen of a soldier with no popup pending writes nothing");

	Unit.bNeedsNewClassPopup = true;
	Expect(class'CoopFollowArmory'.static.PromotionWrites('UIArmory_Promotion', Unit, XComHQ),
		"the promotion screen of a soldier whose new class popup is pending writes");

	Unit.bNeedsNewClassPopup = false;
	Unit.AWCAbilities.Add(1);
	Unit.AWCAbilities[0].bUnlocked = true;
	Expect(class'CoopFollowArmory'.static.PromotionWrites('UIArmory_Promotion', Unit, XComHQ),
		"the promotion screen of a soldier with an AWC ability not shown yet writes");

	Unit.bSeenAWCAbilityPopup = true;
	Expect(!class'CoopFollowArmory'.static.PromotionWrites('UIArmory_Promotion', Unit, XComHQ),
		"the promotion screen of a soldier whose AWC ability popup was shown writes nothing");
}
