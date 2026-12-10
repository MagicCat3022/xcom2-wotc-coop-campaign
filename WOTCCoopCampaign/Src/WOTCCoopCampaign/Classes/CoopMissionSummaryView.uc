//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionSummaryView.uc
//  PURPOSE: Guest: the game's mission summary on the mission map at the mission's end, read-only, with the host's
//           result and numbers (CoopMissionReport). The host's "CoopMissionReturning" comes at the moment the host's
//           own summary opens (CoopLink.HostCloseForReturn); the connection then closes, so this machine's history
//           holds no end frame and its battle data still reads "not won". Every number the game's screen reads from the
//           battle data or the units comes from the report instead; the screen's own formatting and colours stay.
//           Nothing is written: the Chosen's comment after a rescue (TriggerChosenPostMissionComment) is the host's,
//           there is no photo (the poster button and Y are off), and the close ends no mission wait
//           (TACTICALRULES.bWaitingForMissionSummary is the host's). The guest's leave for the return trip waits
//           for the close (CoopLink.FastTick: the world keeps running under the screen). Shown where the game shows its
//           summary (ShownFor), once the mission map's UI is up (PushWhenReady).
//---------------------------------------------------------------------------------------
class CoopMissionSummaryView extends UIMissionSummary;

var bool bWon, bAborted;
var bool bWaiting;    // spawned before the mission map's UI was up: pushed once it is (PushWhenReady)

// Guest, "CoopMissionReturning" (CoopTacticalNet), the report just read: the summary over the mission map. The report can
// come while this machine still loads the map (the host ends its mission as the guest's trip arrives): the summary
// then waits for the map's UI, as the game's red screens do (XComPresentationLayerBase.UIRedScreen). A screen pushed
// in the load's first frames is lost: UIMovie.LoadScreen drops it while the 2D movie's Flash is not inited, and it sits
// in the stack with no clip, so its close never comes (run 20261210-075826-test_mission_load_cut[return]-sm4et_dn,
// B 57.18).
static function Open()
{
	local XComPresentationLayer Pres;
	local XComGameState_MissionSite MissionState;
	local CoopMissionSummaryView View;
	local name Source;

	Pres = `PRES;
	if (!class'CoopSession'.static.InTactical() || Pres == none || Pres.ScreenStack == none)
	{
		`log("summary: none: this machine is not on the mission map",, 'CoopSummary');
		return;
	}
	MissionState = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(`XCOMHQ.MissionRef.ObjectID));
	Source = MissionState != none ? MissionState.GetMissionSource().DataName : '';
	if (!ShownFor(Source))
	{
		`log("summary: none: the game shows no summary after a mission of" @ Source,, 'CoopSummary');
		return;
	}
	if (IsUp())
	{
		return;
	}
	View = Pres.Spawn(class'CoopMissionSummaryView', Pres);
	if (Pres.IsPresentationLayerReady())
	{
		View.PushOver(Pres);
		return;
	}
	View.bWaiting = true;
	View.SetTimer(0.1, true, nameof(PushWhenReady));
	`log("summary: waits for the mission map's UI; 2D movie inited="
		$ class'CoopHarness'.static.BoolStr(Pres.Get2DMovie() != none && Pres.Get2DMovie().bIsInited),, 'CoopSummary');
}

function PushWhenReady()
{
	local XComPresentationLayer Pres;

	Pres = XComPresentationLayer(Owner);
	if (!Pres.IsPresentationLayerReady())
	{
		return;
	}
	ClearTimer(nameof(PushWhenReady));
	bWaiting = false;
	PushOver(Pres);
}

// what XComPresentationLayer.UIMissionSummaryScreen does around the game's summary, the screen itself aside
function PushOver(XComPresentationLayer Pres)
{
	local XComWorldData WorldData;

	if (Pres.m_kTacticalHUD != none)
	{
		Pres.m_kTacticalHUD.Hide();
	}
	Pres.GetActionIconMgr().ShowIcons(false);
	WorldData = class'XComWorldData'.static.GetWorldData();
	if (WorldData != none && WorldData.Volume != none)
	{
		WorldData.Volume.BorderComponent.SetCustomHidden(true);
		WorldData.Volume.BorderComponentDashing.SetCustomHidden(true);
	}
	Pres.ScreenStack.Push(self);
}

// The game skips its summary after the final mission and the first mission of the expansion's story
// (X2TacticalGameRuleset.EndTacticalGame.BeginState: IsFinalMission, IsLostAndAbandonedMission)
static function bool ShownFor(name Source)
{
	return Source != 'MissionSource_Final' && Source != 'MissionSource_LostAndAbandoned';
}

// The summary is on this machine's screen stack, or waits for the mission map's UI: the leave for the return trip
// waits (CoopLink.FastTick)
static function bool IsUp()
{
	local XComPresentationLayerBase Pres;
	local CoopMissionSummaryView View;

	Pres = `PRESBASE;
	if (Pres == none || Pres.ScreenStack == none)
	{
		return false;
	}
	if (Pres.ScreenStack.IsInStack(class'CoopMissionSummaryView'))
	{
		return true;
	}
	foreach Pres.DynamicActors(class'CoopMissionSummaryView', View)
	{
		if (View.bWaiting)
		{
			return true;
		}
	}
	return false;
}

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	m_PosterButton.Hide();
	bWon = class'CoopMissionReport'.default.Result == class'CoopMissionReport'.const.RESULT_SUCCESS;
	bAborted = class'CoopMissionReport'.default.Result == class'CoopMissionReport'.const.RESULT_ABORTED;
	`log("summary: up with the host's report of mission" @ class'CoopMissionReport'.default.Mission $ ":"
		@ class'CoopMissionReport'.static.ResultText(class'CoopMissionReport'.default.Result) $ "; this machine's battle data"
		@ BattleData.ObjectID @ "reads won=" $ class'CoopHarness'.static.BoolStr(BattleData.bLocalPlayerWon),, 'CoopSummary');
}

// UIMissionSummary.OnInit's single-player half, with the host's result
simulated function OnInit()
{
	local int MissionStatus, Killed, Total;
	local string MissionResult;
	local X2MissionTemplate MissionTemplate;
	local GeneratedMissionData GeneratedMission;

	super(UIScreen).OnInit();
	GeneratedMission = class'UIUtilities_Strategy'.static.GetXComHQ().GetGeneratedMissionData(BattleData.m_iMissionID);
	MissionTemplate = class'X2MissionTemplateManager'.static.GetMissionTemplateManager().FindMissionTemplate(GeneratedMission.Mission.MissionName);
	MissionStatus = bWon ? MISSION_SUCCESS : MISSION_FAILURE;
	MissionResult = ResultLine(bWon, bAborted);
	Killed = GetNumEnemiesKilled(Total);
	SetMissionInfo(MissionStatus, MissionResult, BattleData.m_strOpName, m_strMissionTypeLabel,
		MissionTemplate != none ? MissionTemplate.PostMissionType : "", GetObjectiveLabel(), GetObjectiveValue(), GetTurnsLabel(),
		GetTurnsValue(), "", "", m_strEnemiesKilledLabel, GetEnemiesKilled(), m_strSoldiersWoundedLabel, GetSoldiersInjured(),
		m_strSoldiersKilledLabel, GetSoldiersKilled(), m_strRatingLabel, GetMissionRating(), Killed, Total);
	Navigator.Clear();
	`log("summary: shows" @ Plain(MissionResult) $ ";" @ ShownText(self),, 'CoopSummary');
}

// "enemies=5/6 wounded=1 killed=0 turns=7 objective=COMPLETED rating=EXCELLENT": the numbers a mission summary shows,
// for the log: tests/test_debrief.py compares a guest's line with the host's (CoopExperiments.AfterAction)
static function string ShownText(UIMissionSummary Summary)
{
	return "enemies=" $ Plain(Summary.GetEnemiesKilled()) @ "wounded=" $ Plain(Summary.GetSoldiersInjured()) @ "killed="
		$ Plain(Summary.GetSoldiersKilled()) @ "turns=" $ Plain(Summary.GetTurnsValue()) @ "objective="
		$ Plain(Summary.GetObjectiveValue()) @ "rating=" $ Plain(Summary.GetMissionRating());
}

static function string Plain(string Html)
{
	return class'CoopContentTests'.static.PlainText(Html);
}

// The summary's title: MISSION COMPLETE, MISSION ABANDONED or MISSION FAILED, coloured as the game colours it
static function string ResultLine(bool bSuccess, bool bAbort)
{
	if (bSuccess)
	{
		return class'UIUtilities_Text'.static.GetColoredText(default.m_strMissionComplete, eUIState_Good);
	}
	return class'UIUtilities_Text'.static.GetColoredText(bAbort ? default.m_strMissionAbandoned : default.m_strMissionFailed, eUIState_Bad);
}

// The game's counts, from the host's report

static function int GetNumEnemiesKilled(out int iOutTotal)
{
	iOutTotal = class'CoopMissionReport'.default.Numbers.EnemiesTotal;
	return class'CoopMissionReport'.default.Numbers.EnemiesKilled;
}

function int GetNumSoldiersKilled(out int iTotal, optional out int iCaptured)
{
	iTotal = class'CoopMissionReport'.default.Numbers.SoldiersTotal;
	iCaptured = class'CoopMissionReport'.default.Numbers.SoldiersCaptured;
	return class'CoopMissionReport'.default.Numbers.SoldiersKilled;
}

function int GetNumSoldiersInjured(out int iTotal)
{
	iTotal = class'CoopMissionReport'.default.Numbers.SoldiersTotal;
	return class'CoopMissionReport'.default.Numbers.SoldiersInjured;
}

function int GetNumCiviliansKilled(out int iTotal)
{
	iTotal = class'CoopMissionReport'.default.Numbers.CiviliansTotal;
	return class'CoopMissionReport'.default.Numbers.CiviliansKilled;
}

// The game's lines that read the battle data, with the host's result and objective

simulated function string GetObjectiveValue()
{
	local GeneratedMissionData GeneratedMission;

	GeneratedMission = class'UIUtilities_Strategy'.static.GetXComHQ().GetGeneratedMissionData(BattleData.m_iMissionID);
	if (GeneratedMission.Mission.MissionFamily == "Terror" || GeneratedMission.Mission.MissionFamily == "ChosenRetaliation")
	{
		return GetCiviliansSaved();
	}
	return ObjectiveLine(class'CoopMissionReport'.default.Numbers.bObjective);
}

static function string ObjectiveLine(bool bDone)
{
	return bDone ? class'UIUtilities_Text'.static.GetColoredText(default.m_strComplete, eUIState_Good)
		: class'UIUtilities_Text'.static.GetColoredText(default.m_strFailed, eUIState_Bad);
}

// UIMissionSummary.GetTurnsValue's colours for the host's count
simulated function string GetTurnsValue()
{
	return TurnsLine(class'CoopMissionReport'.default.Numbers.Turns);
}

static function string TurnsLine(int Turns)
{
	local eUIState ColorState;

	if (Turns < 0)
	{
		return "";
	}
	if (Turns < 9)
	{
		ColorState = eUIState_Good;
	}
	else if (Turns < 15)
	{
		ColorState = eUIState_Normal;
	}
	else if (Turns < 20)
	{
		ColorState = eUIState_Warning;
	}
	else
	{
		ColorState = eUIState_Bad;
	}
	return class'UIUtilities_Text'.static.GetColoredText(string(Turns), ColorState);
}

simulated function string GetMissionRating()
{
	return RatingLine(bWon, class'CoopMissionReport'.default.Numbers);
}

// UIMissionSummary.GetMissionRating with the host's result and numbers
static function string RatingLine(bool bSuccess, CoopMissionReport.CoopMissionNumbers N)
{
	local int Lost, Percent;

	if (!bSuccess)
	{
		return class'UIUtilities_Text'.static.GetColoredText(default.m_strPoorRating, eUIState_Bad);
	}
	Lost = N.SoldiersKilled + N.SoldiersCaptured;
	Percent = N.SoldiersTotal > 0 ? (Lost * 100) / N.SoldiersTotal : 0;
	if (Lost == 0)
	{
		return class'UIUtilities_Text'.static.GetColoredText(N.SoldiersInjured == 0 ? default.m_strFlawlessRating
			: default.m_strExcellentRating, eUIState_Good);
	}
	if (Percent <= 34)
	{
		return class'UIUtilities_Text'.static.GetColoredText(default.m_strGoodRating, eUIState_Normal);
	}
	if (Percent <= 50)
	{
		return class'UIUtilities_Text'.static.GetColoredText(default.m_strFairRating, eUIState_Warning);
	}
	return class'UIUtilities_Text'.static.GetColoredText(default.m_strPoorRating, eUIState_Bad);
}

// UIMissionSummary.GetSoldiersKilled and GetSoldiersInjured colour a clean count green only in a won mission
function string GetSoldiersKilled()
{
	local int Total;

	return CountLine(GetNumSoldiersKilled(Total), Total, bWon);
}

function string GetSoldiersInjured()
{
	local int Total;

	return CountLine(GetNumSoldiersInjured(Total), Total, bWon);
}

static function string CountLine(int Count, int Total, bool bSuccess)
{
	local eUIState ColorState;
	local int Percent;

	Percent = Total > 0 ? (Count * 100) / Total : 0;
	if (Percent == 0 && bSuccess)
	{
		ColorState = eUIState_Good;
	}
	else if (Percent < 50)
	{
		ColorState = eUIState_Normal;
	}
	else if (Percent < 100)
	{
		ColorState = eUIState_Warning;
	}
	else
	{
		ColorState = eUIState_Bad;
	}
	return class'UIUtilities_Text'.static.GetColoredText(string(Count), ColorState);
}

// Y opens the photo booth in the game's screen: the guest takes no photo
simulated function bool OnUnrealCommand(int ucmd, int arg)
{
	if (ucmd == class'UIUtilities_Input'.const.FXS_BUTTON_Y && CheckInputIsReleaseOrDirectionRepeat(ucmd, arg))
	{
		return true;
	}
	return super.OnUnrealCommand(ucmd, arg);
}

// Continue (A, Enter, Space, the button): the game's takes a photo first
simulated function CloseScreenTakePhoto()
{
	CloseScreen();
}

simulated function CloseScreen()
{
	super(UIScreen).CloseScreen();
	`log("summary: closed by the player",, 'CoopSummary');
}
