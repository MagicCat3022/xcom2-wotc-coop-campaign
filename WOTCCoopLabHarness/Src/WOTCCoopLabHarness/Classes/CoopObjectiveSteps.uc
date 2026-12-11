//---------------------------------------------------------------------------------------
//  FILE:    CoopObjectiveSteps.uc
//  PURPOSE: Harness commands for the campaign's story objectives (X2ObjectiveTemplate, XComGameState_Objective):
//           tests/test_mission.py::test_story_objectives. @objstate NAME... logs the state of each named objective;
//           @objlisteners logs, for every objective in progress with a completion event, whether this machine's event
//           manager has its listener on that event; @skipnarratives NAME... marks the narrative moments of the named
//           objectives as played. @contactchosen contacts a region an unmet Chosen controls, and @chosenstate logs
//           whether XCOM has met each Chosen (tests/test_strategy.py::test_chosen_contact). @objlist logs the
//           mission's objective list and what checks its lines (LogObjectiveList). Result lines use the
//           'CoopObjective' tag.
//---------------------------------------------------------------------------------------
class CoopObjectiveSteps extends Object config(CoopHarness);

// @objlist lists the Kismet frames added since its last call on this map, at most this many
const KISMET_FRAME_LINES = 40;

// @objlist: the start state of the map of its last call, and the last frame it read there (0: no call yet). Config
// only so the defaults may be written
var config int ListedStart;
var config int ListedTo;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Names;
	local string ObjectiveName;

	if (Left(Cmd, 9) ~= "objstate ")
	{
		// "@objstate NAME...": one line per objective template name, "objstate NAME=<not_started|in_progress|complete>"
		Names = SplitString(Mid(Cmd, 9), " ", true);
		foreach Names(ObjectiveName)
		{
			`log("objstate" @ ObjectiveName $ "=" $ StateOf(name(ObjectiveName)),, 'CoopObjective');
		}
	}
	else if (Cmd ~= "objlisteners")
	{
		LogListeners();
	}
	else if (Left(Cmd, 15) ~= "skipnarratives ")
	{
		// "@skipnarratives NAME..." (the baton holder): as the harness's cheat start does for the first mission's moments,
		// so no story movie blocks the game (CIN_Welcome_Labs_Part2 runs 90 s when T1_M1_AutopsyACaptain starts)
		SkipNarratives(SplitString(Mid(Cmd, 15), " ", true));
	}
	else if (Cmd ~= "contactchosen")
	{
		ContactChosenRegion();
	}
	else if (Cmd ~= "chosenstate")
	{
		// one line per Chosen, "chosenstate NAME met=<true|false>"
		LogChosen();
	}
	else if (Cmd ~= "objlist")
	{
		LogObjectiveList();
	}
	else
	{
		return false;
	}
	return true;
}

static function string StateOf(name ObjectiveName)
{
	local XComGameState_Objective Objective;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		if (Objective.GetMyTemplateName() == ObjectiveName)
		{
			switch (Objective.GetStateOfObjective())
			{
				case eObjectiveState_InProgress:
					return "in_progress";
				case eObjectiveState_Completed:
					return "complete";
				default:
					return "not_started";
			}
		}
	}
	return "missing";
}

// Adds every narrative moment of these objectives to their AlreadyPlayedNarratives, so a play-once moment never plays
// (XComGameState_Objective.TriggerNarrativeMoment).
static function SkipNarratives(array<string> Names)
{
	local XComGameState NewGameState;
	local XComGameState_Objective Objective;
	local X2ObjectiveTemplate Template;
	local NarrativeTrigger Trigger;
	local string Moment;
	local int Objectives, Moments;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: narratives played");
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		Template = Objective.GetMyTemplate();
		if (Template == none || Names.Find(string(Objective.GetMyTemplateName())) == INDEX_NONE)
		{
			continue;
		}
		Objectives++;
		Objective = XComGameState_Objective(NewGameState.ModifyStateObject(class'XComGameState_Objective', Objective.ObjectID));
		foreach Template.NarrativeTriggers(Trigger)
		{
			Moment = PathName(Trigger.NarrativeMoment);
			if (Trigger.NarrativeMoment != none && Objective.AlreadyPlayedNarratives.Find(Moment) == INDEX_NONE)
			{
				Objective.AlreadyPlayedNarratives.AddItem(Moment);
				Moments++;
			}
		}
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("skipnarratives objectives=" $ Objectives @ "moments=" $ Moments,, 'CoopObjective');
}

// The baton holder: contact with the first region without contact that an unmet Chosen controls, as the HQ cheat
// SetRegionResLevel makes it (XComGameState_WorldRegion.SetResistanceLevel, the call a finished contact scan makes),
// without its popups. "met" is the Chosen's state in the history after the frame.
static function ContactChosenRegion()
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_AdventChosen Chosen, Found;
	local XComGameState_WorldRegion Region;
	local StateObjectReference RegionRef;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		if (Chosen.bMetXCom)
		{
			continue;
		}
		foreach Chosen.TerritoryRegions(RegionRef)
		{
			Region = XComGameState_WorldRegion(History.GetGameStateForObjectID(RegionRef.ObjectID));
			if (Region != none && !Region.HaveMadeContact())
			{
				Found = Chosen;
				break;
			}
		}
		if (Found != none)
		{
			break;
		}
	}
	if (Found == none)
	{
		`log("contactchosen: no region without contact that an unmet Chosen controls",, 'CoopObjective');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: contact a Chosen's region");
	Region = XComGameState_WorldRegion(NewGameState.ModifyStateObject(class'XComGameState_WorldRegion', Region.ObjectID));
	Region.SetResistanceLevel(NewGameState, eResLevel_Contact);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Found = XComGameState_AdventChosen(History.GetGameStateForObjectID(Found.ObjectID));
	`log("contactchosen region=" $ Region.GetMyTemplateName() @ "chosen=" $ Found.GetMyTemplateName()
		@ "met=" $ class'CoopFormat'.static.BoolStr(Found.bMetXCom),, 'CoopObjective');
}

static function LogChosen()
{
	local XComGameState_AdventChosen Chosen;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		`log("chosenstate" @ Chosen.GetMyTemplateName() @ "met=" $ class'CoopFormat'.static.BoolStr(Chosen.bMetXCom),, 'CoopObjective');
	}
}

// The listener XComGameState_Objective.StartObjective registers on the template's completion event.
static function LogListeners()
{
	local X2EventManager EventManager;
	local XComGameState_Objective Objective;
	local X2ObjectiveTemplate Template;
	local Object SourceObj;
	local bool bRegistered;
	local int Checked, Missing;

	EventManager = `XEVENTMGR;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		Template = Objective.GetMyTemplate();
		if (Objective.GetStateOfObjective() != eObjectiveState_InProgress || Template == none || Template.CompletionEvent == '')
		{
			continue;
		}
		SourceObj = Objective;
		bRegistered = EventManager.IsRegistered(SourceObj, Template.CompletionEvent, ELD_OnStateSubmitted, Objective.OnNarrativeEventTrigger);
		Checked++;
		if (!bRegistered)
		{
			Missing++;
		}
		`log("objlisteners" @ Objective.GetMyTemplateName() @ Template.CompletionEvent @ "registered=" $ class'CoopFormat'.static.BoolStr(bRegistered),, 'CoopObjective');
	}
	`log("objlisteners in_progress=" $ Checked @ "missing=" $ Missing,, 'CoopObjective');
}

// "@objlist": lines that start "objlist ", in this order:
// - the mission, its plot, the history's length and whether the mission has ended (CoopHarness.MissionEnded);
// - each line of the objective list the history holds: XComGameState_ObjectivesList, whose lines the mission's Kismet
//   writes (SeqAct_DisplayMissionObjective) and whose first state in the history the HUD draws (UIObjectiveList);
// - each line this machine's HUD draws (UIObjectiveListItem.Data) and the frame its list last read (SyncedToState);
// - each objective object (XComGameState_ObjectiveInfo): its interactions, whether its listener on 'ObjectInteraction'
//   is registered (XComGameState_InteractiveObject.OnObjectInteraction, through which an interaction such as
//   Interact_PlantBomb fires the Kismet event SeqEvent_OnInteractiveObjectInteracted; the object drops it after its
//   last interaction), the object its actor names and the actor;
// - for the Kismet events of the objectives (LogKismetEvent), how many the map's sequence holds, how many are enabled
//   and how often they fired, and each SeqEvent_OnInteractiveObjectInteracted with the actor it was placed on;
// - the Kismet frames added since the last @objlist on this map, one line each (at most KISMET_FRAME_LINES): each
//   Kismet op that ran makes a frame (XComGameStateContext_Kismet). The first call on a map counts them only;
// - the enemies (the aliens' and the Lost's units): living, living with an AI controller (the units the KillAllAIs
//   cheat selects), dead and removed from play.
static function LogObjectiveList()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_ObjectivesList List, First;
	local ObjectiveDisplayInfo Info;
	local XComTacticalController Controller;
	local UITacticalHUD HUD;
	local UIObjectiveListItem Item;
	local int Lists;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	`log("objlist mission=" $ (BattleData != none ? BattleData.MapData.ActiveMission.sType : "none")
		@ "plot=" $ (BattleData != none ? BattleData.MapData.PlotMapName : "none") @ "frames=" $ History.GetNumGameStates()
		@ "ended=" $ class'CoopFormat'.static.BoolStr(class'CoopHarness'.static.MissionEnded()),, 'CoopObjective');
	foreach History.IterateByClassType(class'XComGameState_ObjectivesList', List)
	{
		Lists++;
		if (First == none)
		{
			First = List;
		}
	}
	`log("objlist state lists=" $ Lists @ "frame=" $ (First != none ? XComGameState(First.Outer).HistoryIndex : -1)
		@ "lines=" $ (First != none ? First.ObjectiveDisplayInfos.Length : 0),, 'CoopObjective');
	if (First != none)
	{
		foreach First.ObjectiveDisplayInfos(Info)
		{
			`log("objlist line" @ DisplayInfoStr(Info) @ "hidden=" $ class'CoopFormat'.static.BoolStr(Info.HideInTactical)
				@ "gp=" $ class'CoopFormat'.static.BoolStr(Info.GPObjective) @ "group=" $ Info.GroupID @ "index=" $ Info.LineIndex
				@ "label=" $ Info.DisplayLabel,, 'CoopObjective');
		}
	}
	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (Controller != none && XComPresentationLayer(Controller.Pres) != none)
	{
		HUD = XComPresentationLayer(Controller.Pres).GetTacticalHUD();
	}
	if (HUD == none || HUD.m_kObjectivesControl == none)
	{
		`log("objlist hud none",, 'CoopObjective');
	}
	else
	{
		`log("objlist hud synced=" $ HUD.m_kObjectivesControl.SyncedToState @ "items=" $ HUD.m_kObjectivesControl.Items.Length,, 'CoopObjective');
		foreach HUD.m_kObjectivesControl.Items(Item)
		{
			`log("objlist hudline" @ DisplayInfoStr(Item.Data) @ "label=" $ Item.Data.DisplayLabel,, 'CoopObjective');
		}
	}
	LogObjectiveObjects();
	LogKismetEvent(class'SeqEvent_OnInteractiveObjectInteracted', true);
	LogKismetEvent(class'SeqEvent_OnUnitKilled', false);
	LogKismetEvent(class'SeqEvent_TeamHasNoPlayableUnitsRemaining', false);
	LogKismetEvent(class'SeqEvent_OnPlayerLoadedFromSave', false);
	LogKismetFrames();
	LogEnemies();
}

// "complete=B failed=B checkbox=B mission=TYPE": what an objective line shows (UIObjectiveListItem.SetCheckboxRow)
static function string DisplayInfoStr(ObjectiveDisplayInfo Info)
{
	return "complete=" $ class'CoopFormat'.static.BoolStr(Info.ShowCompleted) @ "failed=" $ class'CoopFormat'.static.BoolStr(Info.ShowFailed)
		@ "checkbox=" $ class'CoopFormat'.static.BoolStr(Info.ShowCheckBox) @ "mission=" $ Info.MissionType;
}

static function LogObjectiveObjects()
{
	local XComGameStateHistory History;
	local X2EventManager EventManager;
	local XComGameState_ObjectiveInfo ObjInfo;
	local XComGameState_InteractiveObject Obj;
	local XComDestructibleActor Actor;
	local Object SourceObj;
	local array<int> Seen;

	History = `XCOMHISTORY;
	EventManager = `XEVENTMGR;
	foreach History.IterateByClassType(class'XComGameState_ObjectiveInfo', ObjInfo)
	{
		Obj = XComGameState_InteractiveObject(ObjInfo.FindComponentObject(class'XComGameState_InteractiveObject', true));
		if (Obj == none || Seen.Find(Obj.ObjectID) != INDEX_NONE)
		{
			continue;
		}
		Seen.AddItem(Obj.ObjectID);
		// the component lookup can return an older state of the object
		Obj = XComGameState_InteractiveObject(History.GetGameStateForObjectID(Obj.ObjectID));
		SourceObj = Obj;
		Actor = XComDestructibleActor(Obj.GetVisualizer());
		`log("objlist object=" $ Obj.ObjectID @ "used=" $ Obj.InteractionCount $ "/" $ Obj.MaxInteractionCount
			@ "hacked=" $ class'CoopFormat'.static.BoolStr(Obj.bHasBeenHacked)
			@ "listener=" $ class'CoopFormat'.static.BoolStr(EventManager.IsRegistered(SourceObj, 'ObjectInteraction', ELD_OnStateSubmitted, Obj.OnObjectInteraction))
			@ "actor=" $ (Actor != none ? string(Actor.ObjectID) : "none") @ "visualizer=" $ (Obj.GetVisualizer() != none ? PathName(Obj.GetVisualizer()) : "none"),,
			'CoopObjective');
	}
	if (Seen.Length == 0)
	{
		`log("objlist object none",, 'CoopObjective');
	}
}

// The Kismet events of EventClass in this map's sequence, as SeqEvent_X2GameState.FireEvent finds them: how many,
// how many are enabled (CheckActivate fires only those), and their activations. bEach: a line for each one too, with the
// actor it was placed on (Originator) and its path.
static function LogKismetEvent(class<SequenceEvent> EventClass, bool bEach)
{
	local Sequence GameSeq;
	local array<SequenceObject> Found;
	local SequenceObject Entry;
	local SequenceEvent Event;
	local int Enabled, Fired;

	GameSeq = class'WorldInfo'.static.GetWorldInfo().GetGameSequence();
	if (GameSeq == none)
	{
		`log("objlist kismet" @ EventClass.Name @ "no sequence",, 'CoopObjective');
		return;
	}
	GameSeq.FindSeqObjectsByClass(EventClass, true, Found);
	foreach Found(Entry)
	{
		Event = SequenceEvent(Entry);
		Enabled += Event.bEnabled ? 1 : 0;
		Fired += Event.TriggerCount;
		if (bEach)
		{
			`log("objlist kismet" @ EventClass.Name @ "at=" $ PathName(Event) @ "enabled=" $ class'CoopFormat'.static.BoolStr(Event.bEnabled)
				@ "fired=" $ Event.TriggerCount @ "max=" $ Event.MaxTriggerCount
				@ "originator=" $ (Event.Originator != none ? PathName(Event.Originator) : "none"),, 'CoopObjective');
		}
	}
	`log("objlist kismet" @ EventClass.Name @ "events=" $ Found.Length @ "enabled=" $ Enabled @ "fired=" $ Fired,, 'CoopObjective');
}

static function LogKismetFrames()
{
	local XComGameStateHistory History;
	local XComGameStateContext_Kismet Context;
	local int i, StartIndex, From, Found, Listed;

	History = `XCOMHISTORY;
	StartIndex = History.FindStartStateIndex();
	From = (default.ListedTo > 0 && StartIndex == default.ListedStart) ? default.ListedTo + 1 : StartIndex;
	for (i = From; i < History.GetNumGameStates(); i++)
	{
		Context = XComGameStateContext_Kismet(History.GetGameStateFromHistory(i).GetContext());
		if (Context == none)
		{
			continue;
		}
		Found++;
		if (From > StartIndex && Listed < KISMET_FRAME_LINES)
		{
			Listed++;
			`log("objlist kismetframe index=" $ i @ "op=" $ Context.SummaryString(),, 'CoopObjective');
		}
	}
	`log("objlist kismetframes" @ (From > StartIndex ? "since the last objlist" : "since the map's start") @ "from=" $ From
		@ "found=" $ Found @ "listed=" $ Listed,, 'CoopObjective');
	default.ListedStart = StartIndex;
	default.ListedTo = History.GetNumGameStates() - 1;
}

static function LogEnemies()
{
	local XComGameState_Unit Unit;
	local int Alive, AI, Dead, Removed;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!class'CoopTacticalSteps'.static.IsEnemy(Unit))
		{
			continue;
		}
		if (Unit.bRemovedFromPlay)
		{
			Removed++;
		}
		else if (Unit.IsAlive())
		{
			Alive++;
			AI += Unit.ControllingPlayerIsAI() ? 1 : 0;
		}
		else if (Unit.IsDead())
		{
			Dead++;
		}
	}
	`log("objlist enemies alive=" $ Alive @ "ai=" $ AI @ "dead=" $ Dead @ "removed=" $ Removed,, 'CoopObjective');
}
