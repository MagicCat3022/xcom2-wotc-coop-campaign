// In a co-op mission Skulljack and Skullmine hit an ADVENT trooper with the single-player chance, the BASE_CHANCE of
// X2AbilityToHitCalc_StasisLance. In a multiplayer game that class gives 0 (SDK/X2AbilityToHitCalc_StasisLance.uc:81),
// so the templates must hold the co-op calc.
// The editor that runs script tests cannot make the base class see a multiplayer game: its engine is no XComEngine, so
// the XENGINE macro gives none there, and it opens no server (the network manager logs "Failed to create Net Driver").
// The test sets CoopRules.bTestMultiplayer instead. It changes the base class's BASE_CHANCE to 55: the co-op calc
// reads that value, while the base code run on a co-op calc reads the co-op class's own default (70).
// The test reads the game's ability templates, so it runs in template mode (CoopTemplateTests).
// Breaks: CoopRules.SwapAimCalcs leaves X2AbilityToHitCalc_StasisLance in the templates (the calc check fails), or
// CoopToHitCalc_StasisLance.GetHitChance calls the base code in co-op ("chance on a trooper: 70, expected 55").
class CoopTest_SkulljackSinglePlayerChance extends CoopScriptTest;

const TEST_CHANCE = 55;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit Trooper;
	local AvailableTarget Target;
	local int Saved;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_CoopCampaign');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_CoopCampaign');
	Trooper = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvTrooperM1')));
	Submit(Frame);
	Target.PrimaryTarget = Trooper.GetReference();

	class'CoopRules'.static.SwapAimCalcs();
	class'CoopRules'.default.bTestMultiplayer = true;
	Saved = class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE;
	class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE = TEST_CHANCE;
	CheckChance('SKULLJACKAbility', Target);
	CheckChance('SKULLMINEAbility', Target);
	class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE = Saved;
	class'CoopRules'.default.bTestMultiplayer = false;
}

function CheckChance(name AbilityName, AvailableTarget Target)
{
	local X2AbilityToHitCalc Calc;

	Calc = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(AbilityName).AbilityToHitCalc;
	Expect(Calc.Class != class'X2AbilityToHitCalc_StasisLance',
		AbilityName $ " keeps X2AbilityToHitCalc_StasisLance, whose chance is 0 in a multiplayer game");
	ExpectInt(AbilityName $ "'s chance on a trooper", Calc.GetShotBreakdown(none, Target), TEST_CHANCE);
}
