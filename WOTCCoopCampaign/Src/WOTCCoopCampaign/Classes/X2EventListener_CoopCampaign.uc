//---------------------------------------------------------------------------------------
//  FILE:    X2EventListener_CoopCampaign.uc
//  PURPOSE: Tactical start: the host writes the turn mode into the mission's history and, for per-player
//           turns, splits the XCom initiative group by owner (CoopTactical), in a frame of its own right
//           after begin play is submitted. At each XCom turn's begin the host's soldier assignments take effect and
//           soldiers go to their owner's group. Units an ability makes XCom units go to the owner of its user. A unit
//           mind-controlled in a co-op mission joins its controller's group, as in single player.
//           Only when the campaign has a co-op object.
//---------------------------------------------------------------------------------------
class X2EventListener_CoopCampaign extends X2EventListener;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(CreateSplitTemplate());
	Templates.AddItem(CreateMindControlTemplate());
	return Templates;
}

static function X2EventListenerTemplate CreateSplitTemplate()
{
	local X2EventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'X2EventListenerTemplate', Template, 'CoopSplitXComGroup');
	Template.RegisterInTactical = true;
	Template.AddEvent('OnTacticalBeginPlay', OnTacticalBeginPlay);
	Template.AddEvent('PlayerTurnBegun', OnPlayerTurnBegun);
	Template.AddEvent('UnitDied', OnUnitDied);
	Template.AddEvent('AbilityActivated', OnAbilityActivated);
	return Template;
}

// CHL calls X2Effect_MindControl.UpdateAIData at a mind control's start only in single player (CHL issue #188, kept for
// PvP), and a co-op mission with its connection open is not single player (CoopLink). Without that call the controlled
// unit stays in its own group: a soldier an alien controls never acts with the aliens, and an alien a soldier dominates
// keeps its pod's turns. The control's end calls UpdateAIData in every game; with no record of the start it takes the
// unit out of its group and finds no group to give it back to. The listener makes the start's call in the frame that
// applies the control (ELD_Immediate: the event's GameState is that frame, not yet submitted).
static function CHEventListenerTemplate CreateMindControlTemplate()
{
	local CHEventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'CHEventListenerTemplate', Template, 'CoopMindControlGroups');
	Template.RegisterInTactical = true;
	Template.AddCHEvent('MindControlled', OnMindControlled, ELD_Immediate);
	return Template;
}

static protected function EventListenerReturn OnMindControlled(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	JoinControllerGroup(GameState, XComGameState_Unit(EventData), class'Engine'.static.GetEngine().IsSinglePlayerGame());
	return ELR_NoInterrupt;
}

// Unit, mind-controlled in NewGameState, leaves its group for the group of the unit that controls it (the user of the
// frame's ability), in a co-op campaign outside single player (bSinglePlayer: CHL has moved it already). True when it
// moved.
static function bool JoinControllerGroup(XComGameState NewGameState, XComGameState_Unit Unit, bool bSinglePlayer)
{
	local X2Effect_MindControl Effect;

	if (bSinglePlayer || Unit == none || NewGameState == none || class'XComGameState_CoopCampaign'.static.Get() == none)
	{
		return false;
	}
	Effect = new class'X2Effect_MindControl';
	Effect.UpdateAIData(NewGameState, Unit, true);
	`log("mind control: unit" @ Unit.ObjectID @ Unit.GetMyTemplateName() @ "joins its controller's group",, 'CoopContent');
	return true;
}

// Every death in a mission, with what caused it (the frame's ability, its user and that unit's team), for
// the test logs. Logs only.
static protected function EventListenerReturn OnUnitDied(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Unit, Source;
	local XComGameStateContext_Ability AbilityContext;
	local string Cause;

	Unit = XComGameState_Unit(EventData);
	if (Unit == none || class'XComGameState_CoopCampaign'.static.Get() == none)
	{
		return ELR_NoInterrupt;
	}
	AbilityContext = (GameState != none) ? XComGameStateContext_Ability(GameState.GetContext()) : none;
	if (AbilityContext != none)
	{
		Source = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
		Cause = "ability=" $ AbilityContext.InputContext.AbilityTemplateName @ "source=" $ AbilityContext.InputContext.SourceObject.ObjectID
			@ "(" $ ((Source != none) ? (Source.GetMyTemplateName() @ Source.GetTeam()) : "none") $ ")";
	}
	else
	{
		Cause = "context=" $ ((GameState != none) ? string(GameState.GetContext().Class.Name) : "none");
	}
	`log("unit died id=" $ Unit.ObjectID @ Unit.GetMyTemplateName() @ "team=" $ Unit.GetTeam()
		@ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ Cause,, 'CoopContent');
	return ELR_NoInterrupt;
}

// An ability's frame: the units it made XCom units go to the owner of its user (CoopOwnership.InheritOwners), a
// non-soldier also when an earlier control left it an owner, in a frame of their own. The event fires on the machine
// that runs the ability and, for a StandardMove, on every watcher's replay; a move changes no team.
static protected function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState NewGameState;
	local XComGameStateContext_Ability Context;

	Context = (GameState != none) ? XComGameStateContext_Ability(GameState.GetContext()) : none;
	if (Context == none || class'XComGameState_CoopCampaign'.static.Get() == none)
	{
		return ELR_NoInterrupt;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: units an ability made XCom units to its user's owner");
	if (class'CoopOwnership'.static.InheritOwners(GameState, Context.InputContext.SourceObject.ObjectID, NewGameState) > 0)
	{
		`TACTICALRULES.SubmitGameState(NewGameState);
	}
	else
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
	}
	return ELR_NoInterrupt;
}

// Each XCom player turn, on the host, before any XCom group's turn: the soldiers the host assigned during the last turn
// go to their new players (CoopMissionAssign), in a frame of their own. Then soldiers a guest owns that entered play
// during the mission, or that the host gave that guest, go to that guest's group, and soldiers the host took back to
// the host's group (CoopTactical.RegroupOwnedUnits); with shared turns every XCom unit goes into the one XCom group
// (CoopTactical.MergeXComGroups). At the turn's start, so no soldier acts twice in a round.
// A squad nobody owns yet is split between the players first (CoopSquadSplit). It reads the owners after the host's
// assignments: once the host assigned a soldier of such a squad, the squad does not split, and its other soldiers stay
// the host's. Guests get the frames like any other.
static protected function EventListenerReturn OnPlayerTurnBegun(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Player Player;
	local XComGameState NewGameState;
	local int Moved;
	local bool bShared;

	Player = XComGameState_Player(EventData);
	if (Player == none || Player.GetTeam() != eTeam_XCom || !class'CoopRole'.static.IsHost() || class'XComGameState_CoopCampaign'.static.Get() == none)
	{
		return ELR_NoInterrupt;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: soldiers the host assigned in the mission to their new players");
	if (class'CoopMissionAssign'.static.Apply(NewGameState) > 0)
	{
		`TACTICALRULES.SubmitGameState(NewGameState);
	}
	else
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
	}
	bShared = class'CoopTactical'.static.SharedTurns();
	if ((!class'CoopTactical'.default.bSplitXComGroupAtStart && !bShared) || !class'CoopTactical'.static.MissionHasGuests())
	{
		return ELR_NoInterrupt;
	}
	// a campaign that became co-op inside its first mission: its unowned soldiers go round the players first, in a
	// frame of their own, since the regroup below reads the owners from the history
	class'CoopSquadSplit'.static.Apply();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(bShared
		? "Coop: soldiers who joined the mission to the XCom group" : "Coop: soldiers who joined the mission to their owner's group");
	Moved = bShared ? class'CoopTactical'.static.MergeXComGroups(NewGameState) : class'CoopTactical'.static.RegroupOwnedUnits(NewGameState);
	if (Moved > 0)
	{
		`TACTICALRULES.SubmitGameState(NewGameState);
		`log("regroup at XCom turn begin moved=" $ Moved,, 'CoopTactical');
	}
	else
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
	}
	return ELR_NoInterrupt;
}

static protected function EventListenerReturn OnTacticalBeginPlay(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState NewGameState;
	local XComGameState_CoopCampaign Coop;
	local int Mode;
	local bool bRecord, bSplit;

	// The history keeps the turn mode of every mission of a co-op campaign, a mission launched without guests too:
	// a guest may join it while it runs. The XCom group is split only for a co-op mission (CoopTactical.MissionHasGuests):
	// guests were connected when the host launched it (CoopLink closes the connection while the mission is built, so
	// this is remembered, not checked now), or their soldiers wait for them over a transfer or a restart.
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop == none || class'CoopRole'.static.IsGuest())
	{
		return ELR_NoInterrupt;
	}
	Mode = class'CoopTactical'.static.ConfiguredTurnMode();
	bRecord = Coop.TurnMode != Mode;
	bSplit = Mode == class'XComGameState_CoopCampaign'.const.TURNS_PER_PLAYER && class'CoopTactical'.default.bSplitXComGroupAtStart
		&& class'CoopTactical'.static.MissionHasGuests();
	if (bSplit && class'CoopLink'.default.MissionSlots.Length == 0 && class'CoopRole'.default.ConnectedSlots.Length == 0)
	{
		`log("split XCom group at mission start for the guests away at the map change: each of their groups waits for its player",, 'CoopTactical');
	}
	if (!bRecord && !bSplit)
	{
		return ELR_NoInterrupt;
	}
	// Templates register with ELD_OnStateSubmitted: GameState is already in the history and must not be
	// changed, so the split is a frame of its own, submitted right after begin play.
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(bSplit
		? "Coop: split XCom group at mission start" : "Coop: shared turns at mission start");
	if (bRecord)
	{
		Coop = XComGameState_CoopCampaign(NewGameState.ModifyStateObject(class'XComGameState_CoopCampaign', Coop.ObjectID));
		Coop.TurnMode = Mode;
		`log("turn mode of this mission:" @ (Mode == class'XComGameState_CoopCampaign'.const.TURNS_SHARED ? "shared" : "per player"),, 'CoopTactical');
	}
	if ((bSplit && class'CoopTactical'.static.SplitXComGroup(NewGameState) > 0) || bRecord)
	{
		`TACTICALRULES.SubmitGameState(NewGameState);
	}
	else
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
	}
	return ELR_NoInterrupt;
}
