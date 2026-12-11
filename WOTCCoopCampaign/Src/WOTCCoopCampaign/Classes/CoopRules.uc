//---------------------------------------------------------------------------------------
//  FILE:    CoopRules.uc
//  PURPOSE: While a co-op campaign has its connection open, XComEngine.IsMultiPlayerGame() is
//           true (CoopLink explains why) and some game rules switch to their PvP values. The
//           classes registered in XComEngine.ini put the single-player values back, only then:
//             CoopToHitCalc_StandardAim        flank crit: the shooter's own stat, not MP_FLANKING_CRIT_BONUS
//             CoopEffect_Suppression           suppression aim penalty by side, not the PvP one
//             CoopEffect_SpawnShadowbindUnit   a shadow keeps its action points on the turn it appears
//             UIScreenListener_CoopPauseMenu   the pause menu pauses on the Avenger
//           CoopToHitCalc_StasisLance has no ini line: SwapAimCalcs puts it into the Skulljack and Skullmine
//           templates, and it gives them the single-player hit chance instead of 0.
//           Quickload stays blocked on purpose: it would rewind the host under the guests' feet.
//---------------------------------------------------------------------------------------
class CoopRules extends Object config(CoopCampaign);

var config bool bFlankLogged;   // config only so the default may be written
var config bool bTestMultiplayer;   // test hook: CoopMP counts the game as multiplayer (the editor that runs script tests opens no network)

// The class override reaches aim objects created with "new", but most abilities share objects that X2Ability
// builds in its defaultproperties (e.g. default.SimpleStandardAim, which StandardShot uses: run
// mission-20261112-232..., "StandardShot=X2AbilityToHitCalc_StandardAim"). After the templates are created, every
// ability's plain X2AbilityToHitCalc_StandardAim is replaced by a CoopToHitCalc_StandardAim with the same
// settings, and every plain X2AbilityToHitCalc_StasisLance (Skulljack, Skullmine) by a CoopToHitCalc_StasisLance
// (one replacement per shared object). Subclasses (melee, another mod's calc) are left alone.
static function SwapAimCalcs()
{
	local X2AbilityTemplateManager Mgr;
	local X2DataTemplate DataTemplate;
	local X2AbilityTemplate Template;
	local array<X2AbilityToHitCalc> Originals, Copies;
	local X2AbilityToHitCalc Old;
	local int Idx, Swapped;

	Mgr = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	foreach Mgr.IterateTemplates(DataTemplate, none)
	{
		Template = X2AbilityTemplate(DataTemplate);
		if (Template == none || Template.AbilityToHitCalc == none)
		{
			continue;
		}
		Old = Template.AbilityToHitCalc;
		if (Old.Class != class'X2AbilityToHitCalc_StandardAim' && Old.Class != class'X2AbilityToHitCalc_StasisLance')
		{
			continue;
		}
		Idx = Originals.Find(Old);
		if (Idx == INDEX_NONE)
		{
			Originals.AddItem(Old);
			Copies.AddItem(CoopCopy(Old));
			Idx = Copies.Length - 1;
		}
		Template.AbilityToHitCalc = Copies[Idx];
		Swapped++;
	}
	`log("aim calculations: " $ Swapped @ "abilities now use the co-op version (" $ Copies.Length @ "distinct)",, 'CoopRules');
}

// The co-op calc for Old, a plain X2AbilityToHitCalc_StandardAim or X2AbilityToHitCalc_StasisLance, with its settings
static function X2AbilityToHitCalc CoopCopy(X2AbilityToHitCalc Old)
{
	local X2AbilityToHitCalc_StandardAim Aim;
	local CoopToHitCalc_StandardAim NewCalc;
	local CoopToHitCalc_StasisLance Lance;

	Aim = X2AbilityToHitCalc_StandardAim(Old);
	if (Aim == none)
	{
		Lance = new class'CoopToHitCalc_StasisLance';
		Lance.HitModifiers = Old.HitModifiers;
		return Lance;
	}
	NewCalc = new class'CoopToHitCalc_StandardAim';
	NewCalc.bIndirectFire = Aim.bIndirectFire;
	NewCalc.bMeleeAttack = Aim.bMeleeAttack;
	NewCalc.bReactionFire = Aim.bReactionFire;
	NewCalc.bAllowCrit = Aim.bAllowCrit;
	NewCalc.bHitsAreCrits = Aim.bHitsAreCrits;
	NewCalc.bMultiTargetOnly = Aim.bMultiTargetOnly;
	NewCalc.bOnlyMultiHitWithSuccess = Aim.bOnlyMultiHitWithSuccess;
	NewCalc.bGuaranteedHit = Aim.bGuaranteedHit;
	NewCalc.bIgnoreCoverBonus = Aim.bIgnoreCoverBonus;
	NewCalc.FinalMultiplier = Aim.FinalMultiplier;
	NewCalc.BuiltInHitMod = Aim.BuiltInHitMod;
	NewCalc.BuiltInCritMod = Aim.BuiltInCritMod;
	NewCalc.HitModifiers = Aim.HitModifiers;
	return NewCalc;
}

static function bool CoopMP()
{
	return (default.bTestMultiplayer || class'Engine'.static.GetEngine().IsMultiPlayerGame()) && class'CoopRole'.static.CoopActive();
}
