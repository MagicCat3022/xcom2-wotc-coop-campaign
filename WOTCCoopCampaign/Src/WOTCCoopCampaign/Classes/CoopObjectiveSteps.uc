//---------------------------------------------------------------------------------------
//  FILE:    CoopObjectiveSteps.uc
//  PURPOSE: Harness commands for the campaign's story objectives (X2ObjectiveTemplate, XComGameState_Objective):
//           tests/test_mission.py::test_story_objectives. @objstate NAME... logs the state of each named objective;
//           @objlisteners logs, for every objective in progress with a completion event, whether this machine's event
//           manager has its listener on that event; @skipnarratives NAME... marks the narrative moments of the named
//           objectives as played. Result lines use the 'CoopObjective' tag.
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
