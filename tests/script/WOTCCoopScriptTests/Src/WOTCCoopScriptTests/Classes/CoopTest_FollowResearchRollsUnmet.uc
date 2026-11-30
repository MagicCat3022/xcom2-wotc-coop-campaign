// With bMeetsRequirements, ResearchRolls counts only the techs this copy can start, as
// GetAvailableTechsForResearch(, true) does (CoopFollowLists.ResearchRolls): HybridMaterials shows without the Advent
// trooper corpses it costs, but cannot be started then. With it the only tech, the function with requirements rolls a
// breakthrough tech and the one without does not. BreakthroughAssaultRifleDamage has no requirements. The tech
// templates come from the game (CoopTemplateTests).
// Break: ResearchRolls ignores bMeetsRequirements.
class CoopTest_FollowResearchRollsUnmet extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local X2StrategyElementTemplateManager Templates;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Tech');
	Templates = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom');
	Frame.CreateNewStateObject(class'XComGameState_Tech', Templates.FindStrategyElementTemplate('HybridMaterials'));
	Frame.CreateNewStateObject(class'XComGameState_Tech', Templates.FindStrategyElementTemplate('BreakthroughAssaultRifleDamage'));
	Submit(Frame);
	Expect(class'CoopFollowLists'.static.ResearchRolls(true), "ResearchRolls(true) is false while the only tech cannot be paid for");
	Expect(!class'CoopFollowLists'.static.ResearchRolls(false), "ResearchRolls(false) is true while a tech shows");
}
