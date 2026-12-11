//---------------------------------------------------------------------------------------
//  FILE:    CoopObjectiveRepair.uc
//  PURPOSE: Story objectives (XComGameState_Objective) listen for their events in the event manager of the machine
//           that starts them: StartObjective registers the completion and reveal events, and each availability
//           window it opens registers the events of that window's narrative triggers (EnableNarrativeTriggerWindow).
//           Completing an objective starts the next ones the same way, on the machine that completed it. Three ways
//           bring objectives to a machine without those listeners, and the event that should advance the story there
//           then does nothing:
//           - A guest enters the Avenger with the host's history but takes the loaded-save path without a save file
//             (CoopHeadquartersGame.StartMatch), so it has none of the listeners a load restores: right after
//             joining, a guest lacked the listeners of all 44 objectives in progress, and its research of Alien
//             Biotech left T1_M1_AlienBiotech in progress.
//           - A merge state carries objectives but no event manager (XComGameStateNetworkManager.SendMergeGameState),
//             so an objective the partner started arrives without its listeners.
//           - In a mission, a received history or a load can leave the event manager without any objective's listener
//             (CoopListenerRepair, which runs this repair too); the persistent listeners then stay lost on the Avenger.
//           Repair registers, for the objectives as they are in the history, what the game registers for that
//           state: the completion event of an objective in progress, the reveal event of one not yet revealed, and
//           the triggering events of the narrative triggers of every active availability window, except a
//           play-once moment already played (DoNarrativeEventTrigger unregisters those). A listener already
//           registered is left as it is.
//---------------------------------------------------------------------------------------
class CoopObjectiveRepair extends Object;

static function Repair(string Why)
{
	local XComGameState_Objective Objective;
	local X2ObjectiveTemplate Template;
	local NarrativeTrigger Trigger;
	local string Repaired;

	// a merge can reach a guest on the main menu, whose history the next campaign it enters replaces
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none && !class'CoopSession'.static.InTactical())
	{
		return;
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		Template = Objective.GetMyTemplate();
		if (Template == none)
		{
			continue;
		}
		if (Objective.GetStateOfObjective() == eObjectiveState_InProgress)
		{
			if (Template.CompletionEvent != '' && Register(Objective, Template.CompletionEvent, ELD_OnStateSubmitted))
			{
				Repaired @= Objective.GetMyTemplateName() $ ":" $ Template.CompletionEvent;
			}
			if (Template.RevealEvent != '' && !Objective.bIsRevealed && Register(Objective, Template.RevealEvent, ELD_OnStateSubmitted))
			{
				Repaired @= Objective.GetMyTemplateName() $ ":" $ Template.RevealEvent;
			}
		}
		foreach Template.NarrativeTriggers(Trigger)
		{
			if (Trigger.TriggeringEvent == '' || Objective.ActiveAvilabilityWindows.Find(Trigger.AvailabilityWindow) == INDEX_NONE
				|| (Trigger.PlayCount == NPC_Once && Objective.AlreadyPlayedNarratives.Find(PathName(Trigger.NarrativeMoment)) != INDEX_NONE))
			{
				continue;
			}
			if (Register(Objective, Trigger.TriggeringEvent, Trigger.EventDeferral))
			{
				Repaired @= Objective.GetMyTemplateName() $ ":" $ Trigger.TriggeringEvent;
			}
		}
	}
	if (Repaired != "")
	{
		`log("objective listeners repaired after" @ Why $ ":" $ Repaired,, 'CoopCampaign');
	}
}

// Registers the objective's listener on this event as XComGameState_Objective does (persistent across the
// strategy-tactical transitions), unless it is registered already.
static function bool Register(XComGameState_Objective Objective, name EventID, EventListenerDeferral Deferral)
{
	local X2EventManager EventManager;
	local Object SourceObj;

	EventManager = `XEVENTMGR;
	SourceObj = Objective;
	if (EventManager.IsRegistered(SourceObj, EventID, Deferral, Objective.OnNarrativeEventTrigger))
	{
		return false;
	}
	EventManager.RegisterForEvent(SourceObj, EventID, Objective.OnNarrativeEventTrigger, Deferral, , , true);
	return true;
}
