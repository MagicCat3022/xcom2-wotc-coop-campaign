//---------------------------------------------------------------------------------------
//  FILE:    X2DownloadableContentInfo_WOTCCoopCampaign.uc
//  PURPOSE: Mod entry point.
//---------------------------------------------------------------------------------------
class X2DownloadableContentInfo_WOTCCoopCampaign extends X2DownloadableContentInfo;

static event OnLoadedSavedGame()
{
}

// A new campaign starts on this machine: the co-op state of the game played before goes (CoopLink.ForgetCampaign).
static event InstallNewCampaign(XComGameState StartState)
{
	class'CoopLink'.static.ForgetCampaign();
}

// Strategy, just before the map travel to a mission: the host builds the mission without a connection
// (CoopLink explains why).
static event OnPreMission(XComGameState StartGameState, XComGameState_MissionSite MissionState)
{
	class'CoopLink'.static.HostCloseForMission(MissionState);
}

// TransferToNewMission sets PlotMapName but leaves the map command that LoadMissionAsWatcher needs.
// Use the destination's template for the briefing. The mission site still describes the first map.
static event ModifyTacticalTransferStartState(XComGameState TransferStartState)
{
	local XComGameState_BattleData BattleData;

	foreach TransferStartState.IterateByClassType(class'XComGameState_BattleData', BattleData)
	{
		BattleData.m_strMapCommand = "open" @ BattleData.MapData.PlotMapName $ "?game=XComGame.XComTacticalGame";
		class'CoopLink'.static.HostCloseForMission(XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(BattleData.m_iMissionID)),
			BattleData.MapData.ActiveMission.MissionName);
	}
}

// "Operation Iron Shroud - Guerrilla Op" for the guests' loading screen
static function string MissionLabel(XComGameState_MissionSite MissionState)
{
	local string MissionName;

	if (MissionState != none)
	{
		MissionName = MissionState.GeneratedMission.BattleOpName;
		if (MissionState.GetMissionDescription() != "")
		{
			MissionName $= (MissionName == "" ? "" : " - ") $ MissionState.GetMissionDescription();
		}
	}
	return MissionName;
}

// At the game's start, before the main menu: also take Steam invites over, so a game that Steam starts from an
// invite joins the inviting host (CoopSteamJoin).
static event OnPostTemplatesCreated()
{
	class'CoopRules'.static.SwapAimCalcs();
	class'CoopSteamJoin'.static.Init();
}

// Strategy, while the Avenger loads after a mission: the host reopens the connection shortly (CoopLink).
static event OnPostMission()
{
	class'CoopLink'.static.HostBackOnAvenger();
}
