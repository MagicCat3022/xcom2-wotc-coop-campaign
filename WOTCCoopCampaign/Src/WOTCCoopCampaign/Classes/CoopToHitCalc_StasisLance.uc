//---------------------------------------------------------------------------------------
//  FILE:    CoopToHitCalc_StasisLance.uc
//  PURPOSE: The hit chance of Skulljack and Skullmine; CoopRules.SwapAimCalcs puts it into their templates.
//           X2AbilityToHitCalc_StasisLance adds its BASE_CHANCE only outside a multiplayer game
//           (SDK/X2AbilityToHitCalc_StasisLance.uc:81), so in a co-op mission its chance is 0 and only the
//           targets RollForAbilityHit forces to 100 (ADVENT Captains, Codices) can be hit. In co-op this class
//           runs the single-player branch of the base GetHitChance; elsewhere it calls the base code.
//---------------------------------------------------------------------------------------
class CoopToHitCalc_StasisLance extends X2AbilityToHitCalc_StasisLance;

protected function int GetHitChance(XComGameState_Ability kAbility, AvailableTarget kTarget, optional out ShotBreakdown m_ShotBreakdown, optional bool bDebugLog = false)
{
	local ShotBreakdown EmptyShotBreakdown;

	if (!class'CoopRules'.static.CoopMP())
	{
		return super.GetHitChance(kAbility, kTarget, m_ShotBreakdown, bDebugLog);
	}
	m_ShotBreakdown = EmptyShotBreakdown;
	if (XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(kTarget.PrimaryTarget.ObjectID)) != none)
	{
		// the base class's value: an ini that changes the Skulljack chance names that class
		AddModifier(class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE, class'XLocalizedData'.default.BaseChance, m_ShotBreakdown, eHit_Success, bDebugLog);
		FinalizeHitChance(m_ShotBreakdown, bDebugLog);
	}
	return m_ShotBreakdown.FinalHitChance;
}
