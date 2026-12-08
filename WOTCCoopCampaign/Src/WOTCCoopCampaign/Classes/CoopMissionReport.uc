//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionReport.uc
//  PURPOSE: The mission's result, the numbers of the game's mission summary and the statistics of its return flight,
//           from the host for its guests. The host closes the connection at the mission's end
//           (CoopLink.HostCloseForReturn) before its history holds the end frames on any guest, so a guest's battle
//           data still reads "not won", its units miss the last kills and wounds, and its analytics hold none of the
//           mission's. The host sends what its own screens show with "CoopMissionReturning"; the guest's summary
//           (CoopMissionSummaryView) and its return flight (CoopBriefingEnd) show it. A plain Object; the guest's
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

// What the game's return flight lists (UIDropShipBriefing_MissionEnd.PopulateBattleStatistics), as it shows it
struct CoopMissionStats
{
	var string Shots, Damage, Kills, Cover;     // the left list: the share of shots that hit, damage per attack, kills per turn, cover bonus ("" = none)
	var int Records;                            // bit 0 to 3: that left value is a new record
	var string MostDamage, MostShots, MostUnderFire, MovedFurthest;    // the right list: a soldier's name ("" = none)
};

var config int Result;                  // guest: the last mission's result (RESULT_*; 0 = the host sent none)
var config int Mission;                 // guest: the mission of the report (its BattleData's ObjectID; 0 = none)
var config CoopMissionNumbers Numbers;  // guest: the host's mission summary numbers
var config string OpName;               // guest: the mission's operation
var config name MissionType;            // guest: its mission template (the return flight shows its PostMissionType)
var config CoopMissionStats Stats;      // guest: the host's return flight statistics

// Host, at the mission's end (CoopLink.HostCloseForReturn, right before its close)
static function SendReturning()
{
	local array<byte> Params;

	Params = Build();
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionReturning", Params);
}

// "CoopMissionReturning"'s parameters: the result, the mission (its BattleData's ObjectID), the numbers in the order
// of CoopMissionNumbers, the operation, the mission template, then the statistics in the order of CoopMissionStats
static function array<byte> Build()
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	return BuildFrom(ResultOf(BattleData), BattleData.ObjectID, CountMission(BattleData), BattleData.m_strOpName,
		class'UIUtilities_Strategy'.static.GetXComHQ().GetGeneratedMissionData(BattleData.m_iMissionID).Mission.MissionName,
		CountStats(BattleData));
}

static function array<byte> BuildFrom(int Of, int MissionID, CoopMissionNumbers N, string Op, name Type, CoopMissionStats S)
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
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Op, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Type == '' ? "" : string(Type), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.Shots, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.Damage, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.Kills, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.Cover, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(S.Records, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.MostDamage, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.MostShots, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.MostUnderFire, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(S.MovedFurthest, Params);
	`log("mission report: sending" @ ResultText(Of) @ "of mission" @ MissionID $ ":" @ NumbersText(N) $ ";" @ Op
		@ "(" $ Type $ "):" @ StatsText(S),, 'CoopReport');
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

// Host, with CountMission: the statistics the game's return flight lists, counted as it counts them from the
// mission's analytics (UIDropShipBriefing_MissionEnd.PopulateBattleStatistics), with its formats
static function CoopMissionStats CountStats(XComGameState_BattleData BattleData)
{
	local CoopMissionStats S;
	local XComGameState_Analytics Analytics;
	local bool bRecords;
	local float Total, Part;

	Analytics = XComGameState_Analytics(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_Analytics', true));
	if (Analytics == none)
	{
		return S;
	}
	// the game marks a record only after a won mission that is not the campaign's first
	bRecords = BattleData.bLocalPlayerWon && !BattleData.bMissionAborted && !BattleData.m_bIsFirstMission;
	Total = Analytics.GetTacticalFloatValue("ACC_UNIT_SHOTS_TAKEN");
	if (Total > 0)
	{
		Part = Analytics.GetTacticalFloatValue("ACC_UNIT_SUCCESS_SHOTS") / Total;
		S.Shots = class'UIUtilities'.static.FormatPercentage(Part * 100.0f, 2);
		S.Records = S.Records | ((bRecords && Part > Analytics.GetFloatValue("RECORD_SHOTS")) ? 1 : 0);
	}
	Total = Analytics.GetTacticalFloatValue("ACC_UNIT_ATTACKS");
	if (Total > 0)
	{
		Part = Analytics.GetTacticalFloatValue("ACC_UNIT_DEALT_DAMAGE") / Total;
		S.Damage = class'UIUtilities'.static.FormatFloat(Part, 2);
		S.Records = S.Records | ((bRecords && Part > Analytics.GetFloatValue("RECORD_AVERAGE_DAMAGE")) ? 2 : 0);
	}
	Total = Analytics.GetTacticalFloatValue("TURN_COUNT");
	if (Total > 0)
	{
		Part = Analytics.GetTacticalFloatValue("ACC_UNIT_KILLS") / Total;
		S.Kills = class'UIUtilities'.static.FormatFloat(Part, 2);
		S.Records = S.Records | ((bRecords && Part > Analytics.GetFloatValue("RECORD_AVERAGE_KILLS")) ? 4 : 0);
	}
	Total = Analytics.GetTacticalFloatValue("ACC_UNIT_COVER_COUNT");
	if (Total > 0)
	{
		Part = Analytics.GetTacticalFloatValue("ACC_UNIT_COVER_TOTAL") / Total;
		S.Cover = class'UIUtilities'.static.FormatPercentage(Part * 20.0f, 2);
		S.Records = S.Records | ((bRecords && Part > Analytics.GetFloatValue("RECORD_AVERAGE_COVER")) ? 8 : 0);
	}
	S.MostDamage = TopUnitName(Analytics, "ACC_UNIT_DEALT_DAMAGE");
	S.MostShots = TopUnitName(Analytics, "ACC_UNIT_ATTACKS");
	S.MostUnderFire = TopUnitName(Analytics, "ACC_UNIT_ABILITIES_RECIEVED");
	S.MovedFurthest = TopUnitName(Analytics, "ACC_UNIT_MOVEMENT");
	return S;
}

// The soldier with the most of Metric in the mission, by the name the game's return flight gives it; "" = none
static function string TopUnitName(XComGameState_Analytics Analytics, string Metric)
{
	local UnitAnalyticEntry Entry;
	local XComGameState_Unit Unit;

	Entry = Analytics.GetLargestTacticalAnalyticForMetric(Metric);
	Unit = Entry.ObjectID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Entry.ObjectID)) : none;
	return Unit != none ? Unit.GetName(eNameType_FullNick) : "";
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

// Guest, "CoopMissionReturning". A host without the return flight's part sends none of it: it stays empty.
static function Receive(array<byte> Params)
{
	local CoopMissionNumbers N;
	local CoopMissionStats S;
	local string Type;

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
	default.OpName = "";
	default.MissionType = '';
	if (Params.Length > 0)
	{
		default.OpName = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		Type = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		default.MissionType = Type == "" ? '' : name(Type);
		S.Shots = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.Damage = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.Kills = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.Cover = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.Records = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		S.MostDamage = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.MostShots = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.MostUnderFire = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		S.MovedFurthest = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
	}
	default.Stats = S;
	`log("mission report:" @ ResultText(default.Result) @ "of mission" @ default.Mission $ ":" @ NumbersText(N) $ ";"
		@ default.OpName @ "(" $ default.MissionType $ "):" @ StatsText(S),, 'CoopReport');
}

// "shots=62.50% damage=4.20 kills=0.75 cover=30.00% records=0 most damage=Sgt. Ann ... moved furthest=--" for the log
static function string StatsText(CoopMissionStats S)
{
	return "shots=" $ Shown(S.Shots) @ "damage=" $ Shown(S.Damage) @ "kills=" $ Shown(S.Kills) @ "cover=" $ Shown(S.Cover)
		@ "records=" $ S.Records @ "most damage=" $ Shown(S.MostDamage) @ "most shots=" $ Shown(S.MostShots)
		@ "most under fire=" $ Shown(S.MostUnderFire) @ "moved furthest=" $ Shown(S.MovedFurthest);
}

static function string Shown(string Value)
{
	return Value == "" ? "--" : Value;
}

// "enemies=5/6 soldiers killed=1 captured=0 injured=2 of 4 civilians killed=0/0 turns=7 objective=1" for the log
static function string NumbersText(CoopMissionNumbers N)
{
	return "enemies=" $ N.EnemiesKilled $ "/" $ N.EnemiesTotal @ "soldiers killed=" $ N.SoldiersKilled @ "captured="
		$ N.SoldiersCaptured @ "injured=" $ N.SoldiersInjured @ "of" @ N.SoldiersTotal @ "civilians killed="
		$ N.CiviliansKilled $ "/" $ N.CiviliansTotal @ "turns=" $ N.Turns @ "objective=" $ (N.bObjective ? 1 : 0);
}

// "Mission failed" for the log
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
