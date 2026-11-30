// The follower does not build the research list while the tech tree is exhausted (CoopFollowLists.ResearchRolls):
// with no tech to research and no breakthrough tech set, GetAvailableTechsForResearch would roll a breakthrough tech of
// its own and show it. Once the holder's pick (CurrentBreakthroughTech) is merged, the list is the holder's.
// BreakthroughAssaultRifleDamage has no requirements. The tech template comes from the game, so this test runs with the
// game's templates (CoopTemplateTests).
// Break: ResearchRolls does not check XComHQ.CurrentBreakthroughTech.
class CoopTest_FollowResearchRollsExhausted extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Breakthrough;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Tech');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Breakthrough = XComGameState_Tech(Frame.CreateNewStateObject(class'XComGameState_Tech',
		class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate('BreakthroughAssaultRifleDamage')));
	Submit(Frame);
	Expect(class'CoopFollowLists'.static.ResearchRolls(), "ResearchRolls is false with no tech to research and no breakthrough tech set");

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).CurrentBreakthroughTech = Breakthrough.GetReference();
	Submit(Frame);
	Expect(!class'CoopFollowLists'.static.ResearchRolls(), "ResearchRolls is true once the breakthrough tech is set");
}
