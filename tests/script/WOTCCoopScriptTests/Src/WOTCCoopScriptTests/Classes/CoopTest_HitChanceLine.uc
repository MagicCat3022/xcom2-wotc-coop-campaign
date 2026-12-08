// The @hitchance line (CoopTacticalSteps.HitChanceLine) gives the chance the HUD reads for an ability on a target (the
// ability's breakdown), the class of the ability's to-hit calc and CoopRules.CoopMP. tests/test_shared.py
// test_shared_hack reads it for a Skulljack on an ADVENT trooper in a co-op mission and expects the single-player chance.
// The line reads SKULLJACKAbility's calc through an ability state, so the test runs with the game's templates
// (CoopTemplateTests). It counts the game as multiplayer and sets the base class's BASE_CHANCE to 55, as
// CoopTest_SkulljackSinglePlayerChance does, so the line's chance is the co-op calc's and not the shipped 70.
// Break: the line logs another number than the breakdown's chance, names another calc than the template's, or drops
// the breakdown's modifiers.
class CoopTest_HitChanceLine extends CoopScriptTest;

const TEST_CHANCE = 55;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit Trooper;
	local XComGameState_Ability Ability;
	local X2AbilityTemplate Template;
	local string Line;
	local int Saved;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_CoopCampaign');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_Ability');
	class'CoopRules'.static.SwapAimCalcs();
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_CoopCampaign');
	Trooper = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvTrooperM1')));
	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('SKULLJACKAbility');
	Ability = Template.CreateInstanceFromTemplate(Frame);
	Submit(Frame);

	class'CoopRules'.default.bTestMultiplayer = true;
	Saved = class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE;
	class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE = TEST_CHANCE;
	Line = class'CoopTacticalSteps'.static.HitChanceLine(Ability, Trooper);
	class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE = Saved;
	class'CoopRules'.default.bTestMultiplayer = false;

	ExpectText("the Skulljack line", Line, "hitchance SKULLJACKAbility source=");
	ExpectText("the Skulljack line", Line, "target=" $ Trooper.ObjectID @ "AdvTrooperM1 calc=CoopToHitCalc_StasisLance coopmp=true hit="
		$ TEST_CHANCE @ "lancebase=" $ TEST_CHANCE @ "mods=" $ class'XLocalizedData'.default.BaseChance $ ":" $ TEST_CHANCE);
}
