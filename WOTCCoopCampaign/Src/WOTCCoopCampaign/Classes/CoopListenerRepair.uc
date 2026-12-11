//---------------------------------------------------------------------------------------
//  FILE:    CoopListenerRepair.uc
//  PURPOSE: Event listeners that state objects register during a mission go missing after a received history or a
//           load. A partial history replaces the receiver's event manager with the sender's: after one partial history
//           from a rejoined guest that took over first, the host's next save held no listener of an interactive
//           object, a player, the battle data, the AI or a story objective (test_dropwait_rejoin, 33 runs of 33). A
//           guest that loads a running mission from the host's whole history lacks them too (its first take-over
//           repaired 32 to 62 ability listeners), and so does a mission loaded from a save made after such a history:
//           the base load registers only the units' listeners again (X2TacticalGameRuleset.LoadTacticalGame,
//           RefreshEventManagerUnitRegistration), and every other one comes from the event manager the save holds.
//           The Gatecrasher autosave of a live game then ignored the X4 planted on the monument (no 'ObjectInteraction'
//           listener, so no Kismet event), and the mission never ended. The Avatar's mind control lost its countdown
//           on 'PlayerTurnBegun' the same way (avatarmc, 2026-11-14).
//           RepairAll runs after each received history and as this machine takes the turn, RepairListeners as a
//           mission loads (CoopTacticalRuleset.LoadTacticalGame). They register again what the game registers, for
//           the state each object is in now, and leave a listener that is there as it is:
//           - abilities: listeners and event triggers (RepairAbilityListeners);
//           - effects: tick and removal listeners (RepairEffects);
//           - the mission's other state objects: interactive objects, players, the battle data, the AI, the narrative
//             manager, reinforcement countdowns and loot drops (RepairObjectListeners);
//           - story objectives (CoopObjectiveRepair).
//           Each machine repairs only effects that tick where it runs the turn: the host those that tick on a
//           player's turn (player turns begin and end on the host), every machine those that tick on the turn of
//           a group it runs (stun and daze on a guest's own soldiers run on that guest; stunguest, 2026-11-15:
//           a guest's stunned soldier stayed stunned for good). See RepairListeners and RepairEffects.
//           Effects: tick and removal listeners as XComGameState_Effect.PostCreateInit
//             registers them, plus the effect template's own RegisterForEvents. An effect counts as lost
//             only when its first core listener is missing, so nothing is registered twice.
//---------------------------------------------------------------------------------------
class CoopListenerRepair extends Object;

static function RepairAll(string Why)
{
	if (!class'CoopSession'.static.InTactical())
	{
		return;
	}
	RepairListeners(Why);
	CheckEffectRefs(Why);
	CheckVisibilityCache(Why);
}

// RepairAll without its checks, which read the visibility a mission load has not built yet.
static function RepairListeners(string Why)
{
	local int Abilities, Effects, Objects;

	Abilities = RepairAbilityListeners();
	// On a guest, only effects ticking on its own groups' turns. Repairing every effect there (all 17 of an
	// avatarmc run, most of them ticking on the host) was followed by a native crash as the guest's first
	// turn began (XCom2.exe+0xb158a7, 1 run of 3).
	Effects = RepairEffects();
	Objects = RepairObjectListeners();
	class'CoopObjectiveRepair'.static.Repair(Why);
	`log("listener repair after" @ Why $ ": effects repaired=" $ Effects @ "ability listeners repaired=" $ Abilities
		@ "object listeners repaired=" $ Objects,, 'CoopHandoff');
}

// Ability listeners and triggers (X2TacticalGameRuleset.InitAbilityForUnit registers them) that are missing on THIS
// machine are registered again, the way the game's own fixup cheat does (XComCheatManager, FixupRegisterListener).
// Every machine. A unit created mid-mission on another machine
// (a reinforcement, a dropped unit) reached this one as data only: on a guest its OverwatchShot trigger
// (ObjectMoved) was not registered, so its overwatch never fired at the guest's soldiers (overwatchguest,
// 2026-11-15; the host had it). Abilities that unregister their own listener after firing get it back.
static function int RepairAbilityListeners()
{
	local XComGameStateHistory History;
	local X2EventManager EventManager;
	local XComGameState_Unit Unit;
	local XComGameState_Player PlayerState;
	local XComGameState_Ability AbilityState;
	local X2AbilityTemplate Template;
	local AbilityEventListener Listener;
	local X2AbilityTrigger Trigger;
	local X2AbilityTrigger_EventListener TriggerListener;
	local StateObjectReference Ref;
	local Object SourceObj;
	local int Repaired;

	History = `XCOMHISTORY;
	EventManager = `XEVENTMGR;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.bRemovedFromPlay || !Unit.IsAlive())
		{
			continue;
		}
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(Unit.ControllingPlayer.ObjectID));
		foreach Unit.Abilities(Ref)
		{
			AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(Ref.ObjectID));
			Template = (AbilityState != none) ? AbilityState.GetMyTemplate() : none;
			if (Template == none)
			{
				continue;
			}
			SourceObj = AbilityState;
			foreach Template.AbilityEventListeners(Listener)
			{
				if (!EventManager.IsRegistered(SourceObj, Listener.EventID, Listener.Deferral, Listener.EventFn))
				{
					EventManager.RegisterForEvent(SourceObj, Listener.EventID, Listener.EventFn, Listener.Deferral, , FilterFor(Listener.Filter, Unit, PlayerState));
					Repaired++;
				}
			}
			foreach Template.AbilityTriggers(Trigger)
			{
				TriggerListener = X2AbilityTrigger_EventListener(Trigger);
				if (TriggerListener != none && TriggerListener.FixupRegisterListener(AbilityState, FilterFor(TriggerListener.ListenerData.Filter, Unit, PlayerState)))
				{
					Repaired++;
				}
			}
		}
	}
	return Repaired;
}

// The listeners the mission's other state objects register on themselves, as their classes register them, for each
// object in play (bInPlay) and the state it is in now. Most come from OnBeginTacticalPlay, which runs once, as the
// object enters the mission; a reinforcement countdown and a loot drop's expiry come later. A handler that removes its
// listener once its event came is not registered again after that event: an interactive object's destruction, its
// interaction once used up and its hack, and the Chosen's alert (RepairChosenAlert). Not repaired: the listener of the
// one event that marks an object's creation ('AIBlackboardCreated', 'ReinforcementSpawnerCreated', 'LootDropCreated'),
// and the world narrative tracker's (private handlers; its OnBeginTacticalPlay also counts down a cooldown).
// The players' handlers are private too: their OnBeginTacticalPlay registers them again and does nothing else
// (XGPlayer.OnBeginTacticalPlay is empty), and registering a listener that is there adds no second one (each load
// registers the units' listeners again, and a save made after a load holds each once). Returns how many listeners it
// registered, the players' not counted.
static function int RepairObjectListeners()
{
	local XComGameStateHistory History;
	local XComGameState_InteractiveObject InteractiveObject;
	local XComGameState_BattleData BattleData;
	local XComGameState_Player PlayerState;
	local XComGameState_AIPlayerData AIPlayerData;
	local XComGameState_AIBlackboard Blackboard;
	local XComGameState_AIUnitData AIUnitData;
	local XComGameState_NarrativeManager Narrative;
	local XComGameState_AIReinforcementSpawner Spawner;
	local XComGameState_LootDrop LootDrop;
	local array<name> StandardEvents, SequencedEvents;
	local name EventID;
	local int Repaired;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_InteractiveObject', InteractiveObject)
	{
		if (!InteractiveObject.bInPlay)
		{
			continue;
		}
		// Health 0: destroyed (XComGameState_Destructible); below 0: indestructible, or not read from the actor yet
		if (InteractiveObject.Health != 0)
		{
			Repaired += RegisterMissing(InteractiveObject, 'ObjectDestroyed', InteractiveObject.OnObjectDestroyed, ELD_OnStateSubmitted, InteractiveObject);
		}
		if (InteractiveObject.MaxInteractionCount < 0 || InteractiveObject.InteractionCount < InteractiveObject.MaxInteractionCount)
		{
			Repaired += RegisterMissing(InteractiveObject, 'ObjectInteraction', InteractiveObject.OnObjectInteraction, ELD_OnStateSubmitted, InteractiveObject);
		}
		if (!InteractiveObject.bHasBeenHacked)
		{
			Repaired += RegisterMissing(InteractiveObject, 'ObjectHacked', InteractiveObject.OnObjectHacked, ELD_OnStateSubmitted, InteractiveObject);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_BattleData', BattleData)
	{
		if (BattleData.bInPlay)
		{
			Repaired += RegisterMissing(BattleData, 'PlayerTurnBegun', BattleData.OnPlayerTurnBegun, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(BattleData, 'UnitMoveFinished', BattleData.OnUnitMoveFinished, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(BattleData, 'UnitSpawned', BattleData.OnUnitSpawned, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(BattleData, 'AbilityActivated', BattleData.OnAbilityActivated, ELD_OnStateSubmitted);
			Repaired += RepairChosenAlert(BattleData);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_Player', PlayerState)
	{
		if (PlayerState.bInPlay)
		{
			PlayerState.OnBeginTacticalPlay(none);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_AIPlayerData', AIPlayerData)
	{
		if (AIPlayerData.bInPlay)
		{
			Repaired += RegisterMissing(AIPlayerData, 'OnMissionObjectiveComplete', AIPlayerData.OnObjectiveComplete, ELD_OnStateSubmitted, AIPlayerData);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_AIBlackboard', Blackboard)
	{
		if (Blackboard.bInPlay)
		{
			Repaired += RegisterMissing(Blackboard, 'ForceVIPAcquisition', Blackboard.OnObjectiveComplete, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(Blackboard, 'MissionObjectiveMarkedCompleted', Blackboard.OnObjectiveComplete, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(Blackboard, 'MissionObjectiveMarkedFailed', Blackboard.OnObjectiveComplete, ELD_OnStateSubmitted);
			Repaired += RegisterMissing(Blackboard, 'EvacZonePlaced', Blackboard.OnObjectiveComplete, ELD_OnStateSubmitted);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_AIUnitData', AIUnitData)
	{
		if (AIUnitData.bInPlay)
		{
			Repaired += RegisterMissing(AIUnitData, 'UnitMoveFinished', AIUnitData.OnUnitMoveFinished, ELD_OnStateSubmitted);
		}
	}
	foreach History.IterateByClassType(class'XComGameState_NarrativeManager', Narrative)
	{
		if (!Narrative.bInPlay || class'X2TacticalGameRulesetDataStructures'.static.TacticalOnlyGameMode())
		{
			continue;
		}
		StandardEvents.Length = 0;
		SequencedEvents.Length = 0;
		Narrative.GetNarrativeEventNames(StandardEvents, SequencedEvents);
		foreach StandardEvents(EventID)
		{
			Repaired += RegisterMissing(Narrative, EventID, Narrative.OnNarrativeEventTriggered, ELD_OnStateSubmitted);
		}
		foreach SequencedEvents(EventID)
		{
			Repaired += RegisterMissing(Narrative, EventID, Narrative.OnNarrativeEventTriggered_Immediate, ELD_Immediate);
		}
		Repaired += RegisterMissing(Narrative, 'PlayerTurnBegun', Narrative.OnBeginXCOMTurn, ELD_OnStateSubmitted);
	}
	foreach History.IterateByClassType(class'XComGameState_AIReinforcementSpawner', Spawner)
	{
		// OnReinforcementSpawnerCreated: the countdown ticks at its team's turns; the spawner is removed once it spawned
		if (Spawner.bInPlay && !Spawner.bRemoved && Spawner.Countdown > 0)
		{
			Repaired += RegisterMissing(Spawner, 'PlayerTurnBegun', Spawner.OnTurnBegun, ELD_OnStateSubmitted,
				class'XComGameState_Player'.static.GetPlayerState(Spawner.SpawnInfo.Team));
		}
	}
	foreach History.IterateByClassType(class'XComGameState_LootDrop', LootDrop)
	{
		// CreateLootDrop; CheckIfEmptyAndRemoveEvents removes it once the drop is empty
		if (LootDrop.bInPlay && !LootDrop.bRemoved && LootDrop.HasLoot())
		{
			Repaired += RegisterMissing(LootDrop, 'PlayerTurnBegun', LootDrop.OnPlayerTurnBegun, ELD_OnStateSubmitted);
		}
	}
	return Repaired;
}

// The Chosen's alert: XComGameState_BattleData.OnBeginTacticalPlay registers it on a mission with a Chosen's spawning
// tag; the first alert after XCom is seen replaces it with ActivatedChosenSpawnListener, which brings the Chosen at the
// next alien turn and then removes itself. Registers the alert again while the Chosen has not come: no Chosen unit in
// the mission, and neither listener registered. A lost spawn listener comes back as the alert, and the Chosen comes a
// round later.
static function int RepairChosenAlert(XComGameState_BattleData BattleData)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local array<name> SpawningTags;
	local name Tag;
	local Object SourceObj;
	local bool bTagged;

	SourceObj = BattleData;
	if (BattleData.bChosenSpawningDisabledViaKismet
		|| `XEVENTMGR.IsRegistered(SourceObj, 'PlayerTurnBegun', ELD_OnStateSubmitted, BattleData.ActivatedChosenSpawnListener))
	{
		return 0;
	}
	// the tags XComGameState_BattleData.FindChosenOnMissionSpawningTag (private) looks for
	XComHQ = `XCOMHQ;
	SpawningTags = class'XComGameState_HeadquartersAlien'.static.GetAllChosenSpawningTags();
	foreach XComHQ.TacticalGameplayTags(Tag)
	{
		bTagged = bTagged || SpawningTags.Find(Tag) != INDEX_NONE;
	}
	if (!bTagged)
	{
		return 0;
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsChosen())
		{
			return 0;
		}
	}
	return RegisterMissing(BattleData, 'PlayerTurnEnded', BattleData.ActivateChosenAlert, ELD_OnStateSubmitted)
		+ RegisterMissing(BattleData, 'UnitDied', BattleData.ActivateChosenAlertOnUnitDeath, ELD_OnStateSubmitted);
}

// Registers the listener unless it is registered: 1 when it registered it, else 0.
static function int RegisterMissing(Object SourceObj, name EventID, delegate<X2EventManager.OnEventDelegate> EventFn,
	EventListenerDeferral Deferral, optional Object PreFilterObj)
{
	local X2EventManager EventManager;

	EventManager = `XEVENTMGR;
	if (EventManager.IsRegistered(SourceObj, EventID, Deferral, EventFn))
	{
		return 0;
	}
	EventManager.RegisterForEvent(SourceObj, EventID, EventFn, Deferral, , PreFilterObj);
	return 1;
}

// Diagnostic for the rare guest crash as its turn begins (XCom2.exe+0xb158a7, 2026-11-14 and 2026-11-15): both stacks
// pass through the game's stat code for effects ("No StatChange found on effect state object %d"), and it read a
// null pointer. Guess: a unit refers to an effect state this machine does not have. Logs every unit reference
// (AffectedByEffects, AppliedEffects) to an effect state that is missing from the history; changes nothing.
static function CheckEffectRefs(string Why)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local int Missing, Checked;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		foreach Unit.AffectedByEffects(Ref)
		{
			Checked++;
			if (XComGameState_Effect(History.GetGameStateForObjectID(Ref.ObjectID)) == none)
			{
				Missing++;
				`log("effect check: unit" @ Unit.ObjectID @ "(" $ Unit.GetMyTemplateName() $ ") is affected by effect" @ Ref.ObjectID @ "which this machine does not have",, 'CoopHandoff');
			}
		}
		foreach Unit.AppliedEffects(Ref)
		{
			Checked++;
			if (XComGameState_Effect(History.GetGameStateForObjectID(Ref.ObjectID)) == none)
			{
				Missing++;
				`log("effect check: unit" @ Unit.ObjectID @ "(" $ Unit.GetMyTemplateName() $ ") applied effect" @ Ref.ObjectID @ "which this machine does not have",, 'CoopHandoff');
			}
		}
	}
	if (Missing > 0)
	{
		`log("effect check after" @ Why $ ":" @ Missing @ "missing of" @ Checked @ "effect references",, 'CoopHandoff');
	}
}

// Diagnostic for the same crash, after disassembly (2026-11-18): the fault is in the visibility manager's update of
// one viewer/target pair (+0xb15870, fires ObjectVisibilityChanged), called with a null object: the caller read the
// object's cached XComGameState_BaseObject.VisibilityInterface and found it empty. Logs every object whose cache
// does not match its class (has the X2GameRulesetVisibilityInterface but an empty cache, or the reverse), and
// every object a unit sees or is seen by whose cache is empty; changes nothing.
static function CheckVisibilityCache(string Why)
{
	local XComGameStateHistory History;
	local XComGameState_BaseObject Obj, Other;
	local XComGameState_Unit Unit;
	local X2GameRulesetVisibilityManager VisMgr;
	local array<StateObjectReference> Refs;
	local StateObjectReference Ref;
	local array<int> Logged;
	local bool bHasIface, bCached;
	local int Bad, Checked;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_BaseObject', Obj)
	{
		bHasIface = X2GameRulesetVisibilityInterface(Obj) != none;
		bCached = Obj.VisibilityInterface != none;
		if (!bHasIface && !bCached)
		{
			continue;
		}
		Checked++;
		if (bHasIface != bCached)
		{
			Bad++;
			Logged.AddItem(Obj.ObjectID);
			`log("visibility check: object" @ Obj.ObjectID @ "(" $ Obj.Class.Name $ ") iface=" $ bHasIface @ "cached=" $ bCached
				@ "removed=" $ Obj.bRemoved @ "inPlay=" $ Obj.bInPlay,, 'CoopHandoff');
		}
	}
	VisMgr = `TACTICALRULES != none ? `TACTICALRULES.VisibilityMgr : none;
	if (VisMgr != none)
	{
		foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			Refs.Length = 0;
			VisMgr.GetAllVisibleToSource(Unit.ObjectID, Refs);
			VisMgr.GetAllViewersOfTarget(Unit.ObjectID, Refs);
			foreach Refs(Ref)
			{
				Other = History.GetGameStateForObjectID(Ref.ObjectID);
				if (Logged.Find(Ref.ObjectID) != INDEX_NONE)
				{
					continue;
				}
				if (Other == none || Other.VisibilityInterface == none)
				{
					Bad++;
					Logged.AddItem(Ref.ObjectID);
					`log("visibility check: unit" @ Unit.ObjectID @ "has a visibility record with object" @ Ref.ObjectID
						@ ((Other == none) ? "which this machine does not have" : "(" $ Other.Class.Name $ ") whose cache is empty"),, 'CoopHandoff');
				}
			}
		}
	}
	if (Bad > 0)
	{
		`log("visibility check after" @ Why $ ":" @ Bad @ "problems among" @ Checked @ "visible objects",, 'CoopHandoff');
	}
}

// as X2TacticalGameRuleset.GetEventFilterObject (private there)
static function Object FilterFor(AbilityEventFilter EventFilter, XComGameState_Unit FilterUnit, XComGameState_Player FilterPlayer)
{
	switch (EventFilter)
	{
	case eFilter_Unit:
		return FilterUnit;
	case eFilter_Player:
		return FilterPlayer;
	}
	return none;
}

// Ability listeners and triggers that X2TacticalGameRuleset.InitAbilityForUnit registered and that are not
// registered now. Counted only.
static function int CountMissingAbilityListeners()
{
	local XComGameStateHistory History;
	local X2EventManager EventManager;
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local X2AbilityTemplate Template;
	local AbilityEventListener Listener;
	local X2AbilityTrigger Trigger;
	local X2AbilityTrigger_EventListener TriggerListener;
	local StateObjectReference Ref;
	local Object SourceObj, TriggerObj;
	local int Missing;

	History = `XCOMHISTORY;
	EventManager = `XEVENTMGR;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.bRemovedFromPlay)
		{
			continue;
		}
		foreach Unit.Abilities(Ref)
		{
			AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(Ref.ObjectID));
			Template = (AbilityState != none) ? AbilityState.GetMyTemplate() : none;
			if (Template == none)
			{
				continue;
			}
			SourceObj = AbilityState;
			foreach Template.AbilityEventListeners(Listener)
			{
				if (!EventManager.IsRegistered(SourceObj, Listener.EventID, Listener.Deferral, Listener.EventFn))
				{
					Missing++;
				}
			}
			foreach Template.AbilityTriggers(Trigger)
			{
				TriggerListener = X2AbilityTrigger_EventListener(Trigger);
				if (TriggerListener == none)
				{
					continue;
				}
				TriggerObj = (TriggerListener.ListenerData.OverrideListenerSource != none) ? TriggerListener.ListenerData.OverrideListenerSource : AbilityState;
				if (!EventManager.IsRegistered(TriggerObj, TriggerListener.ListenerData.EventID, TriggerListener.ListenerData.Deferral, TriggerListener.ListenerData.EventFn))
				{
					Missing++;
				}
			}
		}
	}
	return Missing;
}

// Active effects: the listeners of XComGameState_Effect.PostCreateInit.
static function int RepairEffects()
{
	local XComGameStateHistory History;
	local XComGameState_Effect Effect;
	local X2Effect_Persistent Template;
	local bool bPlayerRule, bGroupRule;
	local int Repaired;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Effect', Effect)
	{
		if (Effect.bRemoved)
		{
			continue;
		}
		Template = Effect.GetX2Effect();
		if (TargetOf(Effect) != none && TargetOf(Effect).bRemovedFromPlay)
		{
			continue;
		}
		if (Template == none || (TargetOf(Effect) != none && Template.IsTickEveryAction(TargetOf(Effect))))
		{
			continue;
		}
		// only effects that tick where this machine runs the turn: player turns on the host, a group's turn
		// on the machine that runs that group
		bPlayerRule = Template.WatchRule == eGameRule_PlayerTurnBegin || Template.WatchRule == eGameRule_PlayerTurnEnd;
		bGroupRule = Template.WatchRule == eGameRule_UnitGroupTurnBegin || Template.WatchRule == eGameRule_UnitGroupTurnEnd;
		if (!(bPlayerRule && class'CoopRole'.static.IsHost()) && !(bGroupRule && GroupRunsHere(TargetOf(Effect))))
		{
			continue;
		}
		if (Template == none || !CoreListenerMissing(Effect, Template))
		{
			continue;
		}
		RegisterCore(Effect, Template);
		Template.RegisterForEvents(Effect);
		Repaired++;
		`log("listener repair: effect" @ Effect.ObjectID @ Template.EffectName @ "turnsLeft=" $ Effect.iTurnsRemaining,, 'CoopHandoff');
	}
	return Repaired;
}

// The target's group takes its turn on this machine.
static function bool GroupRunsHere(XComGameState_Unit Target)
{
	local XComGameState_AIGroup Group;

	Group = (Target != none) ? Target.GetGroupMembership() : none;
	return Group != none && class'CoopTactical'.static.ControllerOfInitiative(Group) == class'CoopRole'.static.LocalSlot();
}

static function XComGameState_Unit TargetOf(XComGameState_Effect Effect)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Effect.ApplyEffectParameters.TargetStateObjectRef.ObjectID));
}

// The first listener PostCreateInit registers for this effect; true when the effect has one and it is missing.
static function bool CoreListenerMissing(XComGameState_Effect Effect, X2Effect_Persistent Template)
{
	local X2EventManager EventManager;
	local XComGameState_Unit Target;
	local Object ThisObj;

	EventManager = `XEVENTMGR;
	ThisObj = Effect;
	Target = TargetOf(Effect);
	if (Target != none && Template.IsTickEveryAction(Target))
	{
		return !EventManager.IsRegistered(ThisObj, 'AbilityActivated', ELD_OnStateSubmitted, Effect.OnAbilityActivated);
	}
	switch (Template.WatchRule)
	{
	case eGameRule_PlayerTurnBegin:
		return !EventManager.IsRegistered(ThisObj, 'PlayerTurnBegun', ELD_OnStateSubmitted, Effect.OnPlayerTurnTicked);
	case eGameRule_PlayerTurnEnd:
		return !EventManager.IsRegistered(ThisObj, 'PlayerTurnEnded', ELD_OnStateSubmitted, Effect.OnPlayerTurnTicked);
	case eGameRule_UnitGroupTurnBegin:
		return !EventManager.IsRegistered(ThisObj, 'UnitGroupTurnBegun', ELD_OnStateSubmitted, Effect.OnGroupTurnTicked);
	case eGameRule_UnitGroupTurnEnd:
		return !EventManager.IsRegistered(ThisObj, 'UnitGroupTurnEnded', ELD_OnStateSubmitted, Effect.OnGroupTurnTicked);
	}
	if (Template.bRemoveWhenSourceDies || Template.bRemoveWhenTargetDies)
	{
		return !EventManager.IsRegistered(ThisObj, 'UnitDied', ELD_OnStateSubmitted, Effect.OnUnitDiedOrBleedingOut);
	}
	if (!Template.bPersistThroughTacticalGameEnd)
	{
		return !EventManager.IsRegistered(ThisObj, 'UnitRemovedFromPlay', ELD_OnStateSubmitted, Effect.OnUnitRemovedFromPlay);
	}
	return false;     // nothing to probe: leave it alone
}

// The registrations of XComGameState_Effect.PostCreateInit, same order and filters.
static function RegisterCore(XComGameState_Effect Effect, X2Effect_Persistent Template)
{
	local XComGameStateHistory History;
	local X2EventManager EventMgr;
	local XComGameState_Player PlayerState;
	local XComGameState_Unit TargetUnitState, SourceUnitState;
	local XComGameState_AIGroup GroupState;
	local Object ThisObj;

	History = `XCOMHISTORY;
	EventMgr = `XEVENTMGR;
	ThisObj = Effect;

	PlayerState = XComGameState_Player(History.GetGameStateForObjectID(Effect.ApplyEffectParameters.PlayerStateObjectRef.ObjectID));
	if (PlayerState != none && PlayerState.GetTeam() == eTeam_Neutral)
	{
		// as the game does: a civilian's effect ticks on the alien turn
		foreach History.IterateByClassType(class'XComGameState_Player', PlayerState)
		{
			if (PlayerState.GetTeam() == eTeam_Alien)
			{
				break;
			}
		}
	}
	TargetUnitState = TargetOf(Effect);
	if (TargetUnitState != none)
	{
		GroupState = TargetUnitState.GetGroupMembership();
	}
	if (TargetUnitState != none && Template.IsTickEveryAction(TargetUnitState))
	{
		EventMgr.RegisterForEvent(ThisObj, 'AbilityActivated', Effect.OnAbilityActivated, ELD_OnStateSubmitted, 0, TargetUnitState);
	}
	else if (Template.WatchRule == eGameRule_PlayerTurnBegin)
	{
		EventMgr.RegisterForEvent(ThisObj, 'PlayerTurnBegun', Effect.OnPlayerTurnTicked, ELD_OnStateSubmitted, , Template.bIgnorePlayerCheckOnTick ? none : PlayerState);
	}
	else if (Template.WatchRule == eGameRule_PlayerTurnEnd)
	{
		EventMgr.RegisterForEvent(ThisObj, 'PlayerTurnEnded', Effect.OnPlayerTurnTicked, ELD_OnStateSubmitted, , Template.bIgnorePlayerCheckOnTick ? none : PlayerState);
	}
	else if (Template.WatchRule == eGameRule_UnitGroupTurnBegin)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitGroupTurnBegun', Effect.OnGroupTurnTicked, ELD_OnStateSubmitted, , GroupState);
	}
	else if (Template.WatchRule == eGameRule_UnitGroupTurnEnd)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitGroupTurnEnded', Effect.OnGroupTurnTicked, ELD_OnStateSubmitted, , GroupState);
	}

	if (Template.bRemoveWhenSourceDies && Template.bRemoveWhenTargetDies)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitDied', Effect.OnUnitDiedOrBleedingOut, ELD_OnStateSubmitted);
		EventMgr.RegisterForEvent(ThisObj, 'UnitBleedingOut', Effect.OnUnitDiedOrBleedingOut, ELD_OnStateSubmitted);
	}
	else if (Template.bRemoveWhenSourceDies || Template.bRemoveWhenTargetDies)
	{
		SourceUnitState = XComGameState_Unit(History.GetGameStateForObjectID(Template.bRemoveWhenSourceDies
			? Effect.ApplyEffectParameters.SourceStateObjectRef.ObjectID : Effect.ApplyEffectParameters.TargetStateObjectRef.ObjectID));
		EventMgr.RegisterForEvent(ThisObj, 'UnitDied', Effect.OnUnitDiedOrBleedingOut, ELD_OnStateSubmitted, , SourceUnitState);
		EventMgr.RegisterForEvent(ThisObj, 'UnitBleedingOut', Effect.OnUnitDiedOrBleedingOut, ELD_OnStateSubmitted, , SourceUnitState);
	}
	if (Template.bRemoveWhenSourceDamaged)
	{
		SourceUnitState = XComGameState_Unit(History.GetGameStateForObjectID(Effect.ApplyEffectParameters.SourceStateObjectRef.ObjectID));
		EventMgr.RegisterForEvent(ThisObj, 'UnitTakeEffectDamage', Effect.OnSourceUnitTookEffectDamage, ELD_OnStateSubmitted, , SourceUnitState);
	}
	if (Template.bRemoveWhenTargetConcealmentBroken)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitConcealmentBroken', Effect.OnTargetConcealmentBroken, ELD_OnStateSubmitted, , TargetUnitState);
	}
	if (Template.bRemoveWhenSourceDies)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitRemovedFromPlay', Effect.OnUnitRemovedFromPlay, ELD_OnStateSubmitted);
	}
	else if (!Template.bPersistThroughTacticalGameEnd)
	{
		EventMgr.RegisterForEvent(ThisObj, 'UnitRemovedFromPlay', Effect.OnUnitRemovedFromPlay, ELD_OnStateSubmitted, , TargetUnitState);
	}
}
