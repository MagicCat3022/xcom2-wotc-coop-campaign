//---------------------------------------------------------------------------------------
//  FILE:    CoopObjectiveSteps.uc
//  PURPOSE: Harness commands for the campaign's story objectives (X2ObjectiveTemplate, XComGameState_Objective):
//           tests/test_mission.py::test_story_objectives. @objstate NAME... logs the state of each named objective;
//           @objlisteners logs, for every objective in progress with a completion event, whether this machine's event
//           manager has its listener on that event; @skipnarratives NAME... marks the narrative moments of the named
//           objectives as played. @contactchosen contacts a region an unmet Chosen controls, and @chosenstate logs
//           whether XCOM has met each Chosen (tests/test_strategy.py::test_chosen_contact). Result lines use the
//           'CoopObjective' tag.
//---------------------------------------------------------------------------------------
class CoopObjectiveSteps extends Object;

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
		@ "met=" $ class'CoopHarness'.static.BoolStr(Found.bMetXCom),, 'CoopObjective');
}

static function LogChosen()
{
	local XComGameState_AdventChosen Chosen;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		`log("chosenstate" @ Chosen.GetMyTemplateName() @ "met=" $ class'CoopHarness'.static.BoolStr(Chosen.bMetXCom),, 'CoopObjective');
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
		`log("objlisteners" @ Objective.GetMyTemplateName() @ Template.CompletionEvent @ "registered=" $ class'CoopHarness'.static.BoolStr(bRegistered),, 'CoopObjective');
	}
	`log("objlisteners in_progress=" $ Checked @ "missing=" $ Missing,, 'CoopObjective');
}
