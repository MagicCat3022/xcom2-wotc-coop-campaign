//---------------------------------------------------------------------------------------
//  FILE:    CoopRetaliationExpiry.uc
//  PURPOSE: A Retaliation mission that expires while N_XPFirstChosenLocated is in progress completes that objective,
//           and the completion starts N_XPChosenLocated (X2StrategyElement_DefaultMissionSources.RetaliationOnExpire).
//           The game completes the objective on the version the history holds, not on a new version in the expiry's
//           frame. No frame holds the completion, so the holder's batches (CoopSession.FlushBatch) do not send it:
//           the partner gets N_XPChosenLocated in progress and keeps N_XPFirstChosenLocated in progress, an
//           objectives DESYNC at a campaign's first Retaliation (test_soak16, test_retaliation_expiry).
//           The Retaliation source's expiry runs OnExpire: the game's expiry, then the completed objective as a new
//           version in the expiry's frame, with the values the game gave it.
//---------------------------------------------------------------------------------------
class CoopRetaliationExpiry extends Object;

static function Install()
{
	local X2StrategyElementTemplateManager Mgr;
	local array<X2DataTemplate> Templates;
	local X2DataTemplate Template;

	Mgr = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	Mgr.FindDataTemplateAllDifficulties('MissionSource_Retaliation', Templates);
	foreach Templates(Template)
	{
		X2MissionSourceTemplate(Template).OnExpireFn = OnExpire;
	}
}

static function OnExpire(XComGameState NewGameState, XComGameState_MissionSite MissionState)
{
	local XComGameState_Objective Objective;
	local bool bInProgress;

	Objective = class'XComGameState_HeadquartersXCom'.static.GetObjective('N_XPFirstChosenLocated');
	bInProgress = Objective != none && Objective.GetStateOfObjective() == eObjectiveState_InProgress;
	class'X2StrategyElement_DefaultMissionSources'.static.RetaliationOnExpire(NewGameState, MissionState);
	if (bInProgress)
	{
		NewGameState.ModifyStateObject(class'XComGameState_Objective', Objective.ObjectID);
	}
}
