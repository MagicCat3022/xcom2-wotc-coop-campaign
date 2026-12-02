//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionReport.uc
//  PURPOSE: The mission's result for a guest's return screen, and each soldier's kills in the mission for its mission
//           summary. The host's game runs the mission summary and the after-action report alone
//           (CoopLink.HostCloseForReturn closes the connection first), and a guest goes from the mission map straight
//           to its return screen. So the host sends both with "CoopMissionReturning", and the return screen names the
//           result (CoopMissionLoading). The kills come from the host's mission history: a start state archives the
//           frames before it (XComGameStateHistory.ArchiveHistory), so the campaign a guest gets on its way back holds
//           nothing of the mission's start. The whole squad's summary waits for that campaign on the Avenger
//           (CoopDebrief). A plain Object; the guest's report lives in class defaults (they survive the map changes).
//---------------------------------------------------------------------------------------
class CoopMissionReport extends Object config(CoopCampaign);

const RESULT_SUCCESS = 1;
const RESULT_FAILED = 2;
const RESULT_ABORTED = 3;

struct CoopSoldierKills
{
	var int UnitID;
	var int Kills;      // kills in the mission; -1 = not known (the soldier came after its map's start)
};

var config int Result;                      // guest: the last mission's result (RESULT_*; 0 = the host sent none)
var config int Mission;                     // guest: the mission the kills are of (its BattleData's ObjectID; 0 = none)
var config array<CoopSoldierKills> Kills;   // guest: each squad soldier's kills in that mission, as the host counted them

// Host, at the mission's end (CoopLink.HostCloseForReturn, right before its close): the guests' return screen, with the
// result and the kills.
static function SendReturning()
{
	local array<byte> Params;

	Params = Build();
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionReturning", Params);
}

// "CoopMissionReturning"'s parameters: the result, the mission (its BattleData's ObjectID), the number of soldiers,
// then each squad soldier's ObjectID and kills in the mission.
static function array<byte> Build()
{
	return BuildFrom(`XCOMHISTORY.FindStartStateIndex());
}

// Build, with the history index of this map's start state
static function array<byte> BuildFrom(int MapStart)
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<CoopSoldierKills> Rows;
	local CoopSoldierKills Row;
	local array<byte> Params;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ != none)
	{
		foreach XComHQ.Squad(Ref)
		{
			Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
			if (Unit != none)
			{
				Row.UnitID = Unit.ObjectID;
				Row.Kills = MissionKillsOf(Unit, MapStart);
				Rows.AddItem(Row);
			}
		}
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ResultOf(BattleData), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(BattleData.ObjectID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Rows.Length, Params);
	foreach Rows(Row)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Row.UnitID, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Row.Kills, Params);
	}
	`log("mission report: sending the kills in mission" @ BattleData.ObjectID $ ":" @ KillsText(Rows),, 'CoopReport');
	return Params;
}

// Host, in a mission: the unit's kills since the mission began; -1 = not known
static function int MissionKillsOf(XComGameState_Unit Unit, int MapStart)
{
	local int Before;

	Before = KillsAtMissionStart(Unit, MapStart);
	return Before < 0 ? -1 : Unit.GetNumKills() - Before;
}

// Host, in a mission: the unit's kills when the mission began. On the mission's first map, its kills in that map's
// start state (the history index MapStart). A later map of a multi-part mission has a start state of its own, and the
// earlier map's frames are archived: CarryKillsOver kept the count on the unit, with the mission's BattleData. -1 =
// the unit came after its map's start.
static function int KillsAtMissionStart(XComGameState_Unit Unit, int MapStart)
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_Unit AtStart;
	local UnitValue Of, Before;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData != none && Unit.GetUnitValue('CoopKillsMission', Of) && int(Of.fValue) == BattleData.ObjectID
		&& Unit.GetUnitValue('CoopKillsBefore', Before))
	{
		return int(Before.fValue);
	}
	if (MapStart < 0)
	{
		return -1;    // an index of -1 would read the newest state
	}
	AtStart = XComGameState_Unit(History.GetGameStateForObjectID(Unit.ObjectID, eReturnType_Reference, MapStart));
	return AtStart == none ? -1 : AtStart.GetNumKills();
}

// Host, a multi-part mission going on to its next map (ModifyTacticalTransferStartState, before the history adds the
// next map's start state): each unit that start state brings keeps its kills at the mission's start, with the
// mission's BattleData (the next map keeps it; the next mission makes a new one).
static function CarryKillsOver(XComGameState TransferStartState)
{
	CarryKillsOverFrom(TransferStartState, `XCOMHISTORY.FindStartStateIndex());
}

// CarryKillsOver, with the history index of the map's start state
static function CarryKillsOverFrom(XComGameState TransferStartState, int MapStart)
{
	local XComGameState_BattleData BattleData;
	local XComGameState_Unit Unit;
	local int Before;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none)
	{
		return;
	}
	foreach TransferStartState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Before = KillsAtMissionStart(Unit, MapStart);
		if (Before >= 0)
		{
			Unit.SetUnitFloatValue('CoopKillsBefore', Before, eCleanup_Never);
			Unit.SetUnitFloatValue('CoopKillsMission', BattleData.ObjectID, eCleanup_Never);
		}
	}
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

// Guest, "CoopMissionReturning": the result and the kills.
static function Receive(array<byte> Params)
{
	local CoopSoldierKills Row;
	local int Count, i;

	default.Result = 0;
	default.Mission = 0;
	default.Kills.Length = 0;
	if (Params.Length > 0)
	{
		default.Result = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	}
	if (Params.Length > 0)
	{
		default.Mission = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		for (i = 0; i < Count && Params.Length > 0; i++)
		{
			Row.UnitID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
			Row.Kills = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
			default.Kills.AddItem(Row);
		}
	}
	`log("mission report: result" @ ResultText(default.Result),, 'CoopReport');
	`log("mission report: the kills in mission" @ default.Mission $ ":" @ KillsText(default.Kills),, 'CoopReport');
}

// Guest: the soldier's kills in the mission, from the host's report of that mission (BattleData's ObjectID); -1 when
// the report is of another mission or lacks the soldier
static function int MissionKillsFor(int UnitID, int OfMission)
{
	local int Index;

	if (OfMission == 0 || OfMission != default.Mission)
	{
		return -1;
	}
	Index = default.Kills.Find('UnitID', UnitID);
	return Index == INDEX_NONE ? -1 : default.Kills[Index].Kills;
}

// "410=0 422=1" for the log
static function string KillsText(array<CoopSoldierKills> Rows)
{
	local CoopSoldierKills Row;
	local string Out;

	foreach Rows(Row)
	{
		Out $= (Out == "" ? "" : " ") $ Row.UnitID $ "=" $ Row.Kills;
	}
	return Out;
}

// The return screen's line under its title, and the mission summary's (CoopDebrief)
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
