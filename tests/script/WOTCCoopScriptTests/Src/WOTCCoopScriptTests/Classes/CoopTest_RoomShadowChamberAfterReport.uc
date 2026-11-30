// The follower opens the Shadow Chamber only once the report of a finished Shadow Chamber project is seen: before that, the room's
// open shows the report popups, which write "Tech research report popups seen"
// (XComGameState_Tech.DisplayTechCompletePopups). PsiGate is a Shadow Chamber project the room does not delay. The tech
// template comes from the game, so this test runs with the game's templates (CoopTemplateTests).
// Break: OpenRefusal does not check the reports for UIFacility_ShadowChamber, or checks another room's kind of research.
class CoopTest_RoomShadowChamberAfterReport extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Tech');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	XComHQ.bHasVisitedEngineering = true;
	Tech = XComGameState_Tech(Frame.CreateNewStateObject(class'XComGameState_Tech',
		class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate('PsiGate')));
	XComHQ.TechsResearched.AddItem(Tech.GetReference());
	Submit(Frame);
	Expect(class'CoopFollowRooms'.static.OpenRefusal('UIFacility_ShadowChamber') != "", "the Shadow Chamber opened while the PsiGate report was unseen");

	Frame = NewFrame();
	XComGameState_Tech(Frame.ModifyStateObject(class'XComGameState_Tech', Tech.ObjectID)).bSeenResearchCompleteScreen = true;
	Submit(Frame);
	ExpectStr("the refusal once the PsiGate report is seen", class'CoopFollowRooms'.static.OpenRefusal('UIFacility_ShadowChamber'), "");
}
