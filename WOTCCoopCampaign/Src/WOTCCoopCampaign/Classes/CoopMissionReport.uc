//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionReport.uc
//  PURPOSE: What a guest learns of a mission's end. The host's game runs the mission summary and the after-action
//           report alone (CoopLink.HostCloseForReturn closes the connection first), and a guest goes from the mission
//           map straight to its return screen. So the host sends the result, and one line per soldier with news
//           (killed, captured, promoted, wounded), with "CoopMissionReturning". Each guest keeps the lines of its own
//           soldiers, and its return screen shows them (CoopMissionLoading, CoopLoadingScreen). A wounded soldier's
//           days are not in the line: the Avenger rolls them after the return (XComGameState_HeadquartersProjectHealSoldier).
//           A plain Object; the guest's report lives in class defaults (they survive the map changes).
//---------------------------------------------------------------------------------------
class CoopMissionReport extends Object config(CoopCampaign);

const RESULT_SUCCESS = 1;
const RESULT_FAILED = 2;
const RESULT_ABORTED = 3;

var config int Result;              // guest: the last mission's result (RESULT_*; 0 = the host sent none)
var config array<string> Lines;     // guest: that mission's lines on its own soldiers

// Host, at the mission's end (CoopLink.HostCloseForReturn, right before its close): the guests' return screen, with the
// report.
static function SendReturning()
{
	local array<byte> Params;

	Params = Build();
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionReturning", Params);
}

// "CoopMissionReturning"'s parameters: the result, the number of lines, then each line's owner slot and text.
static function array<byte> Build()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<int> Owners;
	local array<string> Texts;
	local array<byte> Params;
	local string News;
	local int Owner, i;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	foreach XComHQ.Squad(Ref)
	{
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
		Owner = class'CoopOwnership'.static.OwnerOf(Unit);
		if (Owner <= class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			continue;
		}
		News = SoldierNews(Unit, BattleData.AllTacticalObjectivesCompleted());
		if (News != "")
		{
			Owners.AddItem(Owner);
			Texts.AddItem(Unit.GetName(eNameType_RankFull) $ ":" @ News);
		}
	}
	if (BattleData.bMissionAborted)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(RESULT_ABORTED, Params);
	}
	else
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(BattleData.bLocalPlayerWon ? RESULT_SUCCESS : RESULT_FAILED, Params);
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Owners.Length, Params);
	for (i = 0; i < Owners.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Owners[i], Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Texts[i], Params);
		`log("mission report: player" @ Owners[i] $ ":" @ Texts[i],, 'CoopReport');
	}
	return Params;
}

// "killed", "captured", "promoted to Sergeant", "wounded", "promoted to Sergeant, wounded"; "" = no news. Wounded: the
// soldier lost health in the mission (the strategy layer heals what it lost, XComGameState_Unit.EndTacticalHealthMod).
// The way back (XComGameStateContext_StrategyGameRule.SquadTacticalToStrategyTransfer) kills a soldier still bleeding
// out unless the squad completed every objective (bSwept: X2TacticalGameRuleset.CleanupTacticalMission recovers it),
// and a captured soldier whose template dies when captured.
static function string SoldierNews(XComGameState_Unit Unit, bool bSwept)
{
	local string News;

	if (Unit.IsDead() || (Unit.bBleedingOut && !bSwept) || (Unit.bCaptured && Unit.GetMyTemplate().bDiesWhenCaptured))
	{
		return "killed";
	}
	if (Unit.bCaptured)
	{
		return "captured";
	}
	if (EarnsPromotion(Unit))
	{
		News = "promoted to" @ class'X2ExperienceConfig'.static.GetRankName(Unit.GetRank() + 1, Unit.GetSoldierClassTemplateName());
	}
	if (Unit.LowestHP < Unit.HighestHP)
	{
		News $= (News == "" ? "" : ", ") $ "wounded";
	}
	return News;
}

// XComGameState_Unit.CanRankUpSoldier without its bRankedUp check. The flag stays from the soldier's last promotion
// (armory, class training, a reward soldier's rank) until CleanupTacticalMission clears it, after the report is built
// and before the after-action promotes.
static function bool EarnsPromotion(XComGameState_Unit Unit)
{
	local int Next;

	Next = Unit.GetRank() + 1;
	return Next < `GET_MAX_RANK && Unit.GetTotalNumKills() >= class'X2ExperienceConfig'.static.GetRequiredKills(Next)
		&& (!class'X2ExperienceConfig'.default.bUseFullXpSystem || Unit.GetXPValue() >= class'X2ExperienceConfig'.static.GetRequiredXp(Next))
		&& Unit.GetStatus() != eStatus_PsiTesting && Unit.GetStatus() != eStatus_Training
		&& !Unit.GetSoldierClassTemplate().bBlockRankingUp;
}

// Guest, "CoopMissionReturning": the result and the lines on this guest's soldiers.
static function Receive(array<byte> Params)
{
	local string Line;
	local int Count, Slot, i;

	default.Result = 0;
	default.Lines.Length = 0;
	if (Params.Length == 0)
	{
		return;    // a host of an older build sends no report
	}
	default.Result = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	for (i = 0; i < Count; i++)
	{
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Line = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		if (Slot == class'CoopRoster'.static.MySlot())
		{
			default.Lines.AddItem(Line);
			`log("mission report:" @ Line,, 'CoopReport');
		}
	}
	`log("mission report: result" @ ResultText() @ "with" @ default.Lines.Length @ "line(s) on this player's soldiers",, 'CoopReport');
}

// The return screen's line under its title.
static function string ResultText()
{
	switch (default.Result)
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
