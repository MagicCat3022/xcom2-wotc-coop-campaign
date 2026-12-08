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

// Tactical, host: a multi-part mission goes on to its next map (XComPlayerController.TransferToNewMission, which
// the kismet's Transfer To New Mission calls; the final mission's lead-up goes on to the showdown). The start
// state is built, the map travel follows. The next map is built as a launched mission is, without a connection,
// and the guests come back and load it (CoopTacticalNet.LoadMissionAsWatcher opens BattleData.m_strMapCommand;
// TransferToNewMission sets only MapData.PlotMapName). The guests' drop-ship briefing shows the mission the transfer
// builds, BattleData.MapData.ActiveMission (TransferToNewMission sets it from the mission definition), with the
// operation and place of the mission site the host started from: the site's own mission is the lead-up.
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
