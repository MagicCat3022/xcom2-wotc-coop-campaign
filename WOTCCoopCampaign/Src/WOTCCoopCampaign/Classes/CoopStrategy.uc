//---------------------------------------------------------------------------------------
//  FILE:    CoopStrategy.uc
//  PURPOSE: Replaces XGStrategy (ModClassOverrides). In a co-op campaign the host's mission launch leaves the Avenger
//           after the world's pause (CoopDeparture), as every other map change from a running Avenger does.
//           Every launch goes through XGStrategy.LaunchTacticalBattle, from XComGameState_MissionSite.ConfirmMission:
//           the Launch button of the Skyranger's arrival (UISkyrangerArrives), Squad Select's launch of a mission with
//           no Skyranger flight (the Avenger defense, a Chosen's assault on the Avenger: UISquadSelect.GoToGeoscape),
//           the final mission (UISquadSelect.CheckForFinalMissionLaunch) and a Chosen's ambush of a covert action
//           (XComGameState_MissionSiteChosenAmbush.StartMission). The launch ends with
//           ConsoleCommand(BattleData.m_strMapCommand) (XGStrategy.uc:556), which loaded the mission map with the world
//           running: the Wwise race of CoopDeparture's header crashed 1 of 965 host launches in the lab (run
//           hlmj3gtg, an Avenger defense).
//           The pause sits between the launch's own work and its map command, which ConsoleCommand keeps until the
//           pause is over. Before its map command the launch has faded the camera to black, hidden the UI and started
//           the mission's loading movie (the XCOM logo for a Skyranger flight, the mission's own movie for the Avenger
//           defense or a Chosen's assault or ambush; the final mission has none and stays black), so the pause runs
//           under that movie or that black screen, and the player sees the loading movie as soon as before.
//           The UI takes no input during the pause (the screen stack's input gate). The screen the launch came from
//           stays on the stack: UISkyrangerArrives answers Enter, Space and A with another launch, which would write
//           frames after the mission's start state. In the game the map loads before the next frame's input.
//           A single-player campaign launches as the game does, and so does a new campaign's first mission
//           (XGStrategy's Initing state): its co-op campaign object comes in that mission (CoopNewCampaign).
//---------------------------------------------------------------------------------------
class CoopStrategy extends XGStrategy;

var bool bKeepMapCommand;  // LaunchTacticalBattle runs in a co-op campaign: ConsoleCommand keeps the map command
var string MapCommand;     // the launch's map command, kept until the world's pause is over
var string Launch;         // the launch, for the log

// The launch waits for the world's pause in a co-op campaign only.
static function bool HoldsLaunch()
{
	return class'CoopRole'.static.CoopActive();
}

function LaunchTacticalBattle(optional int MissionID = -1)
{
	if (!HoldsLaunch())
	{
		`log("leaving the Avenger: the mission launch loads its map at once (no co-op campaign)",, 'CoopDeparture');
		super.LaunchTacticalBattle(MissionID);
		return;
	}
	bKeepMapCommand = true;
	super.LaunchTacticalBattle(MissionID);
	bKeepMapCommand = false;
	if (MapCommand == "")
	{
		`log("leaving the Avenger: the mission launch gave no map command (mission" @ MissionID $ ")",, 'CoopDeparture');
		return;
	}
	Launch = LaunchName(MissionID, MapCommand);
	`log("leaving the Avenger: the mission launch waits for the world's pause under" @ Cover() @ "(co-op campaign):"
		@ Launch,, 'CoopDeparture');
	`SCREENSTACK.IsInputBlocked = true;
	LeaveForMission();
}

// The launch's last line. Its map command waits in a co-op campaign; every other command runs.
function string ConsoleCommand(string Command, optional bool bWriteToLog = true)
{
	if (bKeepMapCommand)
	{
		MapCommand = Command;
		return "";
	}
	return super.ConsoleCommand(Command, bWriteToLog);
}

// The world pauses first, and CoopDeparture calls this again once the pause is over.
function LeaveForMission()
{
	local string Command;

	if (class'CoopDeparture'.static.Hold(Launch, nameof(LeaveForMission), self))
	{
		return;
	}
	Command = MapCommand;
	MapCommand = "";
	super.ConsoleCommand(Command);
}

// "the launch of Operation Fallen Mountain (MissionSource_GuerillaOp, map Plot_TUN_Subway_PsiTrans_01)"
static function string LaunchName(int MissionID, string Command)
{
	local XComGameState_MissionSite Mission;
	local string Map;

	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(MissionID));
	Map = Mid(Command, InStr(Command, " ") + 1);
	if (InStr(Map, "?") >= 0)
	{
		Map = Left(Map, InStr(Map, "?"));
	}
	if (Mission == none)
	{
		return "the launch of mission" @ MissionID @ "(map" @ Map $ ")";
	}
	return "the launch of" @ Mission.GeneratedMission.BattleOpName @ "(" $ Mission.Source $ ", map" @ Map $ ")";
}

// What the player sees while the world is paused: the loading movie the launch started, or the black of its camera fade.
function string Cover()
{
	local PlayerController PC;

	if (class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		return "the loading movie";
	}
	PC = GetALocalPlayerController();
	if (PC != none && PC.PlayerCamera != none && PC.PlayerCamera.bEnableFading && PC.PlayerCamera.FadeAmount >= 1)
	{
		return "a black screen";
	}
	return "the Avenger's last frame";
}
