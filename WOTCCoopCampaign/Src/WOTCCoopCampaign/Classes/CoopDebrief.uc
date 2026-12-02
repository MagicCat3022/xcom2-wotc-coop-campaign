//---------------------------------------------------------------------------------------
//  FILE:    CoopDebrief.uc
//  PURPOSE: The mission summary a guest gets after a mission. The host's game runs the after-action screens alone,
//           and the host's campaign, which the guest gets on its way back, holds what they show: the whole squad
//           with each soldier's player, career kills, promotion, wounds with the days to heal, deaths and captures,
//           and the mission's result and rewards. The kills in the mission come from the host's report instead
//           (CoopMissionReport). The guest reads them once its Avenger is up and before the host's later frames
//           merge (CoopHUDScreen.Ensure, before CoopRoster.GuestLoading), and shows them (CoopDebriefScreen) once
//           the Avenger's base view is on top of the screen stack (Tick): a screen pushed under that view would stay
//           hidden. Each soldier's line reads as the after-action report's (UIAfterAction_ListItem.UpdateData) at the
//           same moment of the campaign:
//             - the squad is XComHQ's at the strategy start the return made: the host's Continue on the after-action
//               report takes the dead and the captured out of the squad, and the way back takes out the soldiers a
//               mission provides;
//             - the promotion follows CleanupTacticalMission, which gives the mission's XP and clears bRankedUp; a
//               soldier's rank at the strategy start is its rank before the mission (ranks change only on the Avenger);
//             - the kills in the mission are the host's count, sent with the result (CoopMissionReport): the history
//               after the return holds nothing of the mission's start. A soldier the count lacks shows none, never
//               its career kills;
//             - the days to heal count from the history's game time, the strategy layer's clock on the Avenger;
//             - a captured soldier the way back killed (XComGameStateContext_StrategyGameRule
//               .SquadTacticalToStrategyTransfer: a template that dies when captured, or one still bleeding out) reads
//               KIA, where the after-action report says CAPTURED: the game counts it dead (XComHQ.DeadCrew).
//           Until the host's post-mission screens end (XComHQPresentationLayer.ExitPostMissionSequence clears
//           XComHQ.MissionRef), the summary and the status line say that the guest waits for the host (WaitText).
//           The summary stays unread until the guest closes it (bUnread): the Avenger reloads when any player joins,
//           rejoins or resyncs (CoopEnterAvenger has no slot filter), and the reload shows an unread summary again
//           while the history's BattleData is still the summary's mission (Arm). A guest that leaves the session forgets
//           the unread summary (Forget): another campaign can reuse the mission's ObjectID.
//           A plain Object; the summary lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopDebrief extends Object config(CoopCampaign);

struct CoopDebriefSoldier
{
	var int UnitID;
	var string Name;        // rank and full name
	var string ClassName;
	var int Owner;          // player slot; the host's for a soldier with no owner
	var string Status;      // the after-action report's word: ACTIVE, a wound (WOUNDED), KIA, CAPTURED
	var int Days;           // days to heal; 0 = none
	var bool bPromote;      // the after-action report's promote mark
	var string Promotion;   // "Promoted to Corporal", "New ability to choose"; "" = none
	var int Kills;          // career kills, as the after-action report counts them
	var int Missions;
	var int MissionKills;   // kills in this mission, every part of it, as the host counted them; -1 = not known
};

var config bool bPending;   // guest: back from a mission; the summary is read once the Avenger is up
var config bool bToShow;    // guest: the summary is read and waits for the Avenger's base view
var config bool bWaiting;   // guest: the host is still in its post-mission screens
var config bool bUnread;    // guest: the summary was read and the player has not closed it
var config int Mission;     // the BattleData's ObjectID of the summary's mission
var config string MissionName;
var config int Result;      // CoopMissionReport.RESULT_*
var config array<CoopDebriefSoldier> Soldiers;
var config array<string> Rewards, GoodNews, BadNews;    // the rewards recap: rewards, and its good and bad effects

// Guest, the host's campaign just received (CoopTacticalNet.EnterAvengerAsGuest): the summary is read on the Avenger
// that opens after a return, and after a reload while the player has not closed the summary of the current mission.
// A return marks the summary unread at once: a reload before the Avenger is up (GuestOnAvenger) is no return anymore.
static function Arm(bool bReturn)
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (bReturn && BattleData != none)
	{
		default.bUnread = true;
		default.Mission = BattleData.ObjectID;
	}
	default.bPending = bReturn || (default.bUnread && BattleData != none && BattleData.ObjectID == default.Mission);
	default.bToShow = false;
}

// Guest, its Avenger up with the host's campaign (CoopHUDScreen.Ensure): after a mission, reads the summary.
static function GuestOnAvenger()
{
	if (!default.bPending || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	default.bPending = false;
	Read();
	default.bWaiting = true;
	default.bToShow = true;
	default.bUnread = true;
}

// The player closed the summary (CoopDebriefScreen.CloseSummary).
static function Closed()
{
	default.bUnread = false;
}

// This guest's session ends (CoopLink.GuestStop, GuestGaveUp, a join to another host, CoopLeaving.HostQuit): the
// summary it had not closed is of a campaign it has left. A new campaign can reuse the mission's ObjectID, so the
// mission goes too.
static function Forget()
{
	default.bUnread = false;
	default.Mission = 0;
}

// Each second (CoopLink.Tick): shows the summary once the Avenger's base view is on top.
static function Tick()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Top;

	if (!default.bToShow || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return;
	}
	Pres = `PRESBASE;
	Top = Pres.ScreenStack.GetCurrentScreen();
	if (UIFacilityGrid(Top) == none && UIAvengerHUD(Top) == none)
	{
		return;
	}
	default.bToShow = false;
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopDebriefScreen', Pres));
}

// The summary, from this machine's history: the last mission, back on the Avenger at the history's strategy start
static function Read()
{
	ReadFrom(`XCOMHISTORY.FindStartStateIndex());
}

// The summary of the last mission, back on the Avenger at the history index StrategyStart
static function ReadFrom(int StrategyStart)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData BattleData;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local CoopDebriefSoldier S;
	local string Unknown;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	default.Mission = BattleData.ObjectID;
	default.MissionName = BattleData.m_strOpName;
	default.Result = class'CoopMissionReport'.static.ResultOf(BattleData);
	default.Soldiers.Length = 0;
	XComHQ = XComGameState_HeadquartersXCom(History.GetGameStateForObjectID(
		`XCOMHQ.ObjectID, eReturnType_Reference, StrategyStart));
	foreach XComHQ.Squad(Ref)
	{
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none && !Unit.bMissionProvided)
		{
			S = SoldierOf(Unit, StrategyStart, BattleData.ObjectID);
			default.Soldiers.AddItem(S);
			if (S.MissionKills < 0)
			{
				Unknown $= (Unknown == "" ? "" : " ") $ S.UnitID;
			}
		}
	}
	if (Unknown != "")
	{
		`log("debrief: no kills in the mission for units" @ Unknown $ ": the host's report is of mission"
			@ class'CoopMissionReport'.default.Mission $ ", this one is" @ BattleData.ObjectID,, 'CoopDebrief');
	}
	ReadRecap(StrategyStart);
	LogSummary();
}

// A soldier's line. Mission: the mission's BattleData (its ObjectID names the host's report). The soldier at the
// strategy start has its rank from before the mission.
static function CoopDebriefSoldier SoldierOf(XComGameState_Unit Unit, int StrategyStart, int Mission)
{
	local CoopDebriefSoldier S;
	local XComGameState_Unit Before;
	local int Ignored;

	S.UnitID = Unit.ObjectID;
	S.Name = Unit.GetName(eNameType_RankFull);
	S.ClassName = Unit.GetSoldierClassTemplate() == none ? "" : Unit.GetSoldierClassTemplate().DisplayName;
	S.Owner = class'CoopOwnership'.static.OwnerOf(Unit);
	if (S.Owner == class'CoopOwnership'.const.NO_OWNER)
	{
		S.Owner = class'XComGameState_CoopCampaign'.const.SLOT_HOST;    // the host plays a soldier no player owns
	}
	S.Kills = Unit.GetNumKills();
	S.Missions = Unit.GetNumMissions();
	S.MissionKills = class'CoopMissionReport'.static.MissionKillsFor(Unit.ObjectID, Mission);
	Before = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID, eReturnType_Reference, StrategyStart));
	if (!Unit.IsAlive())
	{
		S.Status = class'UIAfterAction_ListItem'.default.m_strKIA;
	}
	else if (Unit.bCaptured)
	{
		S.Status = class'UIAfterAction_ListItem'.default.m_strMIA;
	}
	else if (Unit.IsInjured() || Unit.GetStatus() == eStatus_Healing)
	{
		S.Status = Caps(Unit.GetWoundStatus(Ignored, true));
		S.Days = HealDays(Unit);
	}
	else
	{
		S.Status = class'UIAfterAction_ListItem'.default.m_strActive;
	}
	S.bPromote = Unit.ShowPromoteIcon();
	if (Unit.IsAlive() && !Unit.bCaptured)
	{
		if (Unit.CanRankUpSoldier())
		{
			S.Promotion = "Promoted to" @ class'X2ExperienceConfig'.static.GetRankName(Unit.GetRank() + 1, Unit.GetSoldierClassTemplateName());
		}
		else if (Before != none && Unit.GetRank() > Before.GetRank())
		{
			// the host promoted the soldier before it sent the campaign
			S.Promotion = "Promoted to" @ class'X2ExperienceConfig'.static.GetRankName(Unit.GetRank(), Unit.GetSoldierClassTemplateName());
		}
		else if (S.bPromote)
		{
			S.Promotion = "New ability to choose";
		}
	}
	return S;
}

// The after-action report's days to heal (UIAfterAction_ListItem.UpdateData: the hours of the soldier's heal project,
// whole days rounded up), with the history's game time for the strategy layer's clock: the host's after-action report
// runs on the same time (XGStrategy.LoadingGame sets the clock from it).
static function int HealDays(XComGameState_Unit Unit)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersProjectHealSoldier Project, Heal;
	local XComGameState_GameTime Time;
	local int Hours;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_HeadquartersProjectHealSoldier', Project)
	{
		if (Project.ProjectFocus.ObjectID == Unit.ObjectID)
		{
			Heal = Project;
		}
	}
	if (Heal == none)
	{
		return 0;
	}
	if (Heal.MakingProgress())
	{
		Time = XComGameState_GameTime(History.GetSingleGameStateObjectForClass(class'XComGameState_GameTime'));
		Hours = class'X2StrategyGameRulesetDataStructures'.static.DifferenceInHours(Heal.CompletionDateTime, Time.CurrentTime);
	}
	else
	{
		Hours = Heal.GetProjectedNumHoursRemaining();    // a paused project: the after-action report's estimate
	}
	return Hours <= 0 ? 0 : (Hours + 23) / 24;
}

// The rewards recap of the return (ProcessMissionResults): the newest Resistance HQ since the strategy start that has
// one. ExitPostMissionSequence clears it once the host's recap closes.
static function ReadRecap(int StrategyStart)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersResistance ResHQ;

	History = `XCOMHISTORY;
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	while (ResHQ != none && ResHQ.GetParentGameState().HistoryIndex >= StrategyStart
		&& ResHQ.RecapRewardsStrings.Length + ResHQ.RecapGlobalEffectsGood.Length + ResHQ.RecapGlobalEffectsBad.Length == 0)
	{
		ResHQ = XComGameState_HeadquartersResistance(History.GetPreviousGameStateForObject(ResHQ));
	}
	default.Rewards.Length = 0;
	default.GoodNews.Length = 0;
	default.BadNews.Length = 0;
	if (ResHQ != none && ResHQ.GetParentGameState().HistoryIndex >= StrategyStart)
	{
		default.Rewards = ResHQ.RecapRewardsStrings;
		default.GoodNews = ResHQ.RecapGlobalEffectsGood;
		default.BadNews = ResHQ.RecapGlobalEffectsBad;
	}
}

static function LogSummary()
{
	local CoopDebriefSoldier S;

	`log("debrief:" @ default.MissionName $ ":" @ class'CoopMissionReport'.static.ResultText(default.Result) $ ";"
		@ default.Soldiers.Length @ "soldiers; rewards:" @ JoinList(default.Rewards, " | ") $ "; good:"
		@ JoinList(default.GoodNews, " | ") $ "; bad:" @ JoinList(default.BadNews, " | "),, 'CoopDebrief');
	foreach default.Soldiers(S)
	{
		`log("debrief soldier: unit=" $ S.UnitID $ "; name=" $ S.Name $ "; owner=" $ S.Owner $ "; status=" $ S.Status
			$ "; days=" $ S.Days $ "; promote=" $ class'CoopHarness'.static.BoolStr(S.bPromote) $ "; kills=" $ S.Kills
			$ "; missions=" $ S.Missions $ "; mission kills=" $ S.MissionKills $ "; promotion=" $ S.Promotion,, 'CoopDebrief');
	}
}

static function string JoinList(array<string> Items, string Between)
{
	local string Out, Item;

	foreach Items(Item)
	{
		Out $= (Out == "" ? "" : Between) $ Item;
	}
	return Out;
}

// On the Avenger: HostWait. "" elsewhere.
static function string WaitText()
{
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return "";
	}
	return HostWait();
}

// "Waiting for Ann to finish reviewing the mission." while the host is in its post-mission screens after the summary's
// mission. Once the host's XComHQ has no mission, "" for good (logged once): the host's next launch sets one again.
static function string HostWait()
{
	if (!default.bWaiting)
	{
		return "";
	}
	if (`XCOMHQ.MissionRef.ObjectID == 0)
	{
		default.bWaiting = false;
		`log("debrief:" @ class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			@ "is back on the Avenger",, 'CoopDebrief');
		return "";
	}
	return "Waiting for" @ class'CoopChat'.static.Escape(class'CoopRoster'.static.DisplayName(
		class'XComGameState_CoopCampaign'.const.SLOT_HOST)) @ "to finish reviewing the mission.";
}

// The status line's (CoopStatusLine): the wait, while the summary is closed (it shows the wait itself)
static function string StatusLine()
{
	local string Text;

	Text = WaitText();
	if (Text != "" && `SCREENSTACK.IsInStack(class'CoopDebriefScreen'))
	{
		return "";
	}
	return Text;
}
