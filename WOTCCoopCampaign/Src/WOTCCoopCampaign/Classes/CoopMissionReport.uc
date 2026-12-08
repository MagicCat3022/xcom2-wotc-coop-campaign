//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionReport.uc
//  PURPOSE: The mission's result and the numbers of the game's mission summary, from the host for its guests. The host
//           closes the connection at the mission's end (CoopLink.HostCloseForReturn) before its history holds the end
//           frames on any guest, so a guest's battle data still reads "not won" and its units miss the last kills and
//           wounds. The host sends what its own summary screen shows with "CoopMissionReturning"; the guest's summary
//           (CoopMissionSummaryView) and its return screen (CoopMissionLoading) show it. A plain Object; the guest's
//           report lives in class defaults (they survive the map changes).
//---------------------------------------------------------------------------------------
class CoopMissionReport extends Object config(CoopCampaign);

const RESULT_SUCCESS = 1;
const RESULT_FAILED = 2;
const RESULT_ABORTED = 3;

// What UIMissionSummary counts (UIMissionSummary.uc:367-560), as numbers
struct CoopMissionNumbers
{
	var int EnemiesKilled, EnemiesTotal;    // GetNumEnemiesKilled
	var int SoldiersKilled, SoldiersCaptured, SoldiersInjured, SoldiersTotal;    // GetNumSoldiersKilled, GetNumSoldiersInjured
	var int CiviliansKilled, CiviliansTotal;    // GetNumCiviliansKilled: civilians and resistance soldiers
	var int Turns;           // the XCom player's turns (GetTurnsValue); -1 = no XCom player
	var bool bObjective;     // a strategy objective completed (GetObjectiveValue)
};

var config int Result;                  // guest: the last mission's result (RESULT_*; 0 = the host sent none)
var config int Mission;                 // guest: the mission of the report (its BattleData's ObjectID; 0 = none)
var config CoopMissionNumbers Numbers;  // guest: the host's mission summary numbers

// Host, at the mission's end (CoopLink.HostCloseForReturn, right before its close)
static function SendReturning()
{
	local array<byte> Params;

	Params = Build();
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionReturning", Params);
}

// "CoopMissionReturning"'s parameters: the result, the mission (its BattleData's ObjectID), then the numbers in the
// order of CoopMissionNumbers
static function array<byte> Build()
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	return BuildFrom(ResultOf(BattleData), BattleData.ObjectID, CountMission(BattleData));
}

static function array<byte> BuildFrom(int Of, int MissionID, CoopMissionNumbers N)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Of, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(MissionID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.EnemiesKilled, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.EnemiesTotal, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.SoldiersKilled, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.SoldiersCaptured, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.SoldiersInjured, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.SoldiersTotal, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.CiviliansKilled, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.CiviliansTotal, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.Turns, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(N.bObjective ? 1 : 0, Params);
	`log("mission report: sending" @ ResultText(Of) @ "of mission" @ MissionID $ ":" @ NumbersText(N),, 'CoopReport');
	return Params;
}

// Host, on the mission map at its end: the numbers the game's mission summary shows, counted as it counts them
// (UIMissionSummary, single player: XGBattle_SP's human player). The summary's own functions read its screen's battle
// data and need the screen, which the game pushes only after this send.
static function CoopMissionNumbers CountMission(XComGameState_BattleData BattleData)
{
	local CoopMissionNumbers N;
	local array<XComGameState_Unit> Soldiers;
	local XComGameState_Unit Unit;
	local XComGameState_Player PlayerState;
	local XComGameStateHistory History;
	local int ResistanceTotal;

	N.EnemiesKilled = class'UIMissionSummary'.static.GetNumEnemiesKilled(N.EnemiesTotal);
	XGBattle_SP(`BATTLE).GetHumanPlayer().GetOriginalUnits(Soldiers, true);
	N.SoldiersTotal = Soldiers.Length;
	foreach Soldiers(Unit)
	{
		if (Unit.kAppearance.bGhostPawn)
		{
			continue;
		}
		// a soldier still bleeding out dies on the way back unless the squad swept the map (GetNumSoldiersKilled)
		if (Unit.IsDead() || (Unit.IsBleedingOut() && !BattleData.AllTacticalObjectivesCompleted()))
		{
			N.SoldiersKilled++;
		}
		else if (Unit.bCaptured)
		{
			N.SoldiersCaptured++;
		}
		if (Unit.WasInjuredOnMission())
		{
			N.SoldiersInjured++;
		}
	}
	N.CiviliansKilled = class'Helpers'.static.GetNumCiviliansKilled(N.CiviliansTotal, true)
		+ class'Helpers'.static.GetNumResistanceSoldiersKilled(ResistanceTotal, true);
	N.CiviliansTotal += ResistanceTotal;
	N.Turns = -1;
	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Player', PlayerState)
	{
		if (PlayerState.GetTeam() == eTeam_XCom)
		{
			N.Turns = PlayerState.PlayerTurnCount;
			break;
		}
	}
	N.bObjective = BattleData.OneStrategyObjectiveCompleted();
	return N;
}

// The result (RESULT_*) a mission's battle data holds
static function int ResultOf(XComGameState_BattleData BattleData)
{
	if (BattleData.bMissionAborted)
	{
		return RESULT_ABORTED;
	}
	return BattleData.bLocalPlayerWon ? RESULT_SUCCESS : RESULT_FAILED;
}

// Guest, "CoopMissionReturning"
static function Receive(array<byte> Params)
{
	local CoopMissionNumbers N;

	default.Result = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	default.Mission = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.EnemiesKilled = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.EnemiesTotal = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.SoldiersKilled = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.SoldiersCaptured = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.SoldiersInjured = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.SoldiersTotal = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.CiviliansKilled = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.CiviliansTotal = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.Turns = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	N.bObjective = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params) != 0;
	default.Numbers = N;
	`log("mission report:" @ ResultText(default.Result) @ "of mission" @ default.Mission $ ":" @ NumbersText(N),, 'CoopReport');
}

// "enemies=5/6 soldiers killed=1 captured=0 injured=2 of 4 civilians killed=0/0 turns=7 objective=1" for the log
static function string NumbersText(CoopMissionNumbers N)
{
	return "enemies=" $ N.EnemiesKilled $ "/" $ N.EnemiesTotal @ "soldiers killed=" $ N.SoldiersKilled @ "captured="
		$ N.SoldiersCaptured @ "injured=" $ N.SoldiersInjured @ "of" @ N.SoldiersTotal @ "civilians killed="
		$ N.CiviliansKilled $ "/" $ N.CiviliansTotal @ "turns=" $ N.Turns @ "objective=" $ (N.bObjective ? 1 : 0);
}

// The return screen's line under its title
static function string ResultText(int Of)
{
	switch (Of)
	{
	case RESULT_SUCCESS:
		return "Mission successful";
	case RESULT_FAILED:
		return "Mission failed";
	case RESULT_ABORTED:
		return "Mission aborted";
	}
	return "Mission over";
}
