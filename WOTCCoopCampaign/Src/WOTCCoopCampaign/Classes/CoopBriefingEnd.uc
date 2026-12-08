//---------------------------------------------------------------------------------------
//  FILE:    CoopBriefingEnd.uc
//  PURPOSE: The game's return-flight screen on a guest's way back to the Avenger (CoopMissionLoading.ShowBriefing),
//           read-only: the operation, the mission's type, the result and the squad's statistics from the host's
//           report (CoopMissionReport). The host closes the connection at the mission's end, so the guest's history
//           holds no end frame (its battle data reads "not won") and its analytics none of the mission's (spike Q1).
//           Its tips never touch the history (UIDropShipBriefingBase.AddSeenTip writes the start state), it never
//           offers the continue key, and it plays no post-mission line: the game picks that line with `SYNC_RAND,
//           which on a guest draws from its own random stream (UIDropShipBriefing_MissionEnd.PlayPostMissionNarrative).
//           Loaded into the modal movie above CoopLoadingScreen's black backdrop, not on the screen stack.
//---------------------------------------------------------------------------------------
class CoopBriefingEnd extends UIDropShipBriefing_MissionEnd dependson(CoopMissionReport);

// UIDropShipBriefing_MissionEnd.InitScreen with the host's report in place of the battle data and the analytics. The
// result goes in the first updatePostBriefing call: a second call drew both statistics pages over each other (spike
// run T2).
simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local X2MissionTemplate MissionTemplate;
	local XComGameState_CampaignSettings SettingsState;
	local Texture2D PosterTexture;
	local name MissionType;
	local int Result;

	super(UIDropShipBriefingBase).InitScreen(InitController, InitMovie, InitName);

	LeftList = Spawn(class'UIList', self);
	LeftList.bAnimateOnInit = false;
	LeftList.InitList('leftListMC');

	RightList = Spawn(class'UIList', self);
	RightList.bAnimateOnInit = false;
	RightList.InitList('rightListMC');

	LaunchButton = Spawn(class'UIButton', self).InitButton('launchButtonMC');
	LaunchButton.bIsVisible = false;
	LaunchButton.DisableNavigation();

	Result = class'CoopMissionReport'.default.Result;
	MissionType = class'CoopMissionReport'.default.MissionType;
	if (MissionType != '')
	{
		MissionTemplate = class'X2MissionTemplateManager'.static.GetMissionTemplateManager().FindMissionTemplate(MissionType);
	}
	// the guest's own latest poster, as the game shows the player's; none on a main menu with no campaign loaded
	SettingsState = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (SettingsState != none && PosterShows())
	{
		PosterTexture = `XENGINE.m_kPhotoManager.GetLatestPoster(SettingsState.GameIndex);
	}

	MC.BeginFunctionOp("updatePostBriefing");
	MC.QueueString(class'CoopMissionReport'.default.OpName);
	MC.QueueString(MissionTemplate != none ? MissionTemplate.PostMissionType : "");
	MC.QueueString(ResultLine(Result));
	MC.QueueString(GetTip(eTip_Strategy));
	MC.QueueString(m_strLoadingText);
	if (PosterTexture != none)
	{
		MC.QueueString("img:///" $ PathName(PosterTexture));
	}
	MC.EndOp();

	PopulateBattleStatistics();
	SetTimer(1.0f, true, nameof(Update));
	MC.SetNum("_xscale", 172);
	MC.SetNum("_yscale", 172);
	Show();
	`log("drop-ship briefing: the return flight shows the host's result" @ class'CoopMissionReport'.static.ResultText(Result)
		@ "of" @ class'CoopMissionReport'.default.OpName @ "(" $ MissionType $ "):"
		@ class'CoopMissionReport'.static.StatsText(class'CoopMissionReport'.default.Stats)
		$ "; no post-mission line (the game draws it from this machine's random stream)",, 'CoopLoading');
}

// The result as the game's return-flight screen words and colours it; none when the host sent no report
static function string ResultLine(int Result)
{
	switch (Result)
	{
	case class'CoopMissionReport'.const.RESULT_SUCCESS:
		return class'UIUtilities_Text'.static.GetColoredText(class'UIMissionSummary'.default.m_strMissionComplete, eUIState_Good);
	case class'CoopMissionReport'.const.RESULT_FAILED:
		return class'UIUtilities_Text'.static.GetColoredText(class'UIMissionSummary'.default.m_strMissionFailed, eUIState_Bad);
	case class'CoopMissionReport'.const.RESULT_ABORTED:
		return class'UIUtilities_Text'.static.GetColoredText(class'UIMissionSummary'.default.m_strMissionAbandoned, eUIState_Bad);
	}
	return "";
}

// The poster shows unless the player turned the automatic mission photo off and took no photo this mission; a photo
// they took shows once (CHL's UIDropShipBriefing_MissionEnd.InitScreen, issue #1453)
static function bool PosterShows()
{
	if (class'CHHelpers'.default.bDisableAutomaticMissionPhoto && !class'CHHelpers'.default.bManualPhotoTakenOnLastMission)
	{
		return false;
	}
	class'CHHelpers'.default.bManualPhotoTakenOnLastMission = false;
	return true;
}

// The game's two lists of the squad's statistics (UIDropShipBriefing_MissionEnd.PopulateBattleStatistics), with the
// host's values (CoopMissionReport.CountStats)
simulated function PopulateBattleStatistics()
{
	local CoopMissionReport.CoopMissionStats Stats;

	Stats = class'CoopMissionReport'.default.Stats;
	LeftList.ClearItems();
	AddStat(LeftList, 'PostStatLeftRowItem', m_strSuccessfulShotPercentage, Stats.Shots, (Stats.Records & 1) != 0, false);
	AddStat(LeftList, 'PostStatLeftRowItem', m_strAverageDamagePerAttack, Stats.Damage, (Stats.Records & 2) != 0, false);
	AddStat(LeftList, 'PostStatLeftRowItem', m_strAverageEnemiesKilledPerTurn, Stats.Kills, (Stats.Records & 4) != 0, false);
	AddStat(LeftList, 'PostStatLeftRowItem', m_strAverageCoverBonus, Stats.Cover, (Stats.Records & 8) != 0, false);
	RightList.ClearItems();
	AddStat(RightList, 'PostStatRightRowItem', m_strDealtMostDamage, Stats.MostDamage, false, true);
	AddStat(RightList, 'PostStatRightRowItem', m_strTookMostShots, Stats.MostShots, false, true);
	AddStat(RightList, 'PostStatRightRowItem', m_strMostUnderFire, Stats.MostUnderFire, false, true);
	AddStat(RightList, 'PostStatRightRowItem', m_strMovedFurthest, Stats.MovedFurthest, false, true);
}

function AddStat(UIList List, name ItemID, string Label, string Value, bool bRecord, bool bAlignRight)
{
	Spawn(class'UIDropShipBriefing_ListItem', List.ItemContainer).InitListItem(ItemID, Label,
		(Value == "" ? "--" : Value) $ (bRecord ? " " $ m_strNewRecord : ""), bAlignRight);
}

// The tips in their order, with no write to the history
simulated function int GetNextTip(ETipTypes eTip)
{
	local int iTipIndex;

	iTipIndex = GetNextTipInternal(eTip);
	if (iTipIndex == -1)
	{
		ResetTipCounter(eTip);
		iTipIndex = GetNextTipInternal(eTip);
	}
	return iTipIndex;
}

// A new tip every 10 s, as the game's; no continue key
simulated function Update()
{
	TipCycle = (TipCycle + 1) % 10;
	if (TipCycle == 0)
	{
		MC.FunctionString("updateTip", GetTip(eTip_Strategy));
	}
}
