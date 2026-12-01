//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalSteps.uc
//  PURPOSE: Harness commands for mission turns that leave a unit's usual group (tests/test_tactical.py): the
//           Skirmisher's interrupt step, and what a unit carries (effects, group). Harm and kills for the mission's
//           report (tests/test_exit.py). Unit specs as in CoopContentTests. Result lines use the 'CoopTacSteps' tag.
//---------------------------------------------------------------------------------------
class CoopTacticalSteps extends Actor;

var string InterruptSource, InterruptTarget;
var bool bInterruptArmed;

static function CoopTacticalSteps EnsureSpawned(Actor Spawner)
{
	local CoopTacticalSteps Steps;

	foreach Spawner.AllActors(class'CoopTacticalSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopTacticalSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Args;

	if (Left(Cmd, 8) ~= "effects ")
	{
		// "@effects SPEC": that unit's active effects with their turns left, its action points and its group
		LogEffects(Mid(Cmd, 8));
	}
	else if (Cmd ~= "xgroups")
	{
		// "@xgroups": every group with an XCom unit in it, whether or not it is in the turn order
		LogXComGroups();
	}
	else if (Cmd ~= "towers")
	{
		// "@towers": every ADVENT tower actor with the state object it names, and the interactive-object states on
		// the towers' tiles
		LogTowers();
	}
	else if (Cmd ~= "vischeck")
	{
		// "@vischeck": the history indexes of the visibility manager's newest and oldest frames, the history's last
		// index, and the objects the newest frame names which have no state at its index
		LogVisibilityCheck();
	}
	else if (Left(Cmd, 4) ~= "hit ")
	{
		// "@hit SRC ABILITY SLOT N [contest:K]": SRC uses ABILITY on the N-th (from 0, by object ID) living soldier of
		// player SLOT, on whichever side it is, as @useability does
		Args = SplitString(Mid(Cmd, 4), " ", true);
		if (Args.Length < 4)
		{
			`log("hit: needs SRC ABILITY SLOT N",, 'CoopTacSteps');
		}
		else
		{
			Hit(Args[0], name(Args[1]), int(Args[2]), int(Args[3]), (Args.Length > 4 && Left(Args[4], 8) ~= "contest:") ? int(Mid(Args[4], 8)) : -1);
		}
	}
	else if (Left(Cmd, 10) ~= "interrupt ")
	{
		// "@interrupt SPEC TARGET" (the machine that runs the aliens' turns): at the next alien group's turn
		// begin, SPEC interrupts it as the Skirmisher's reaction does when TARGET moves in its view
		// (XComGameState_Ability.SkirmisherInterruptListener): SkirmisherInterrupt on TARGET, then
		// InterruptInitiativeTurn with the one-member group its effect makes
		Args = SplitString(Mid(Cmd, 10), " ", true);
		if (Args.Length < 2)
		{
			`log("interrupt: needs SPEC TARGET",, 'CoopTacSteps');
		}
		else
		{
			EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).ArmInterrupt(Args[0], Args[1]);
		}
	}
	else if (Cmd ~= "unitsnow")
	{
		// "@unitsnow": every XCom unit on the map as this machine has it now: owner, tile, health, action points
		LogUnitsNow();
	}
	else if (Left(Cmd, 7) ~= "damage " || Left(Cmd, 9) ~= "addkills ")
	{
		// "@damage SPEC N": N damage to that unit, as the DamageUnit cheat does. "@addkills SPEC N": N more kills on
		// that soldier's record; "rankup=true": it has the kills for the next rank (CoopMissionReport.EarnsPromotion)
		Args = SplitString(Mid(Cmd, InStr(Cmd, " ") + 1), " ", true);
		if (Args.Length < 2)
		{
			`log("damage, addkills: need SPEC N",, 'CoopTacSteps');
		}
		else if (Left(Cmd, 7) ~= "damage ")
		{
			Damage(Args[0], int(Args[1]));
		}
		else
		{
			AddKills(Args[0], int(Args[1]));
		}
	}
	else
	{
		return false;
	}
	return true;
}

static function Damage(string Spec, int Amount)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local X2Effect_ApplyWeaponDamage DamageEffect;
	local EffectAppliedData ApplyData;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("damage: no unit" @ Spec,, 'CoopTacSteps');
		return;
	}
	// an area-damage frame: it asks no questions of a shooter (XComTacticalCheatManager.DamageUnit)
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, class'XComGameStateContext_AreaDamage'.static.CreateXComGameStateContext());
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	DamageEffect = new class'X2Effect_ApplyWeaponDamage';
	DamageEffect.EffectDamageValue.Damage = Amount;
	ApplyData.AbilityResultContext.HitResult = eHit_Success;
	ApplyData.TargetStateObjectRef = Unit.GetReference();
	DamageEffect.ApplyEffect(ApplyData, Unit, NewGameState);
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("damage unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ "hp=" $ int(Unit.GetCurrentStat(eStat_HP))
		@ "dead=" $ class'CoopHarness'.static.BoolStr(Unit.IsDead()),, 'CoopTacSteps');
}

static function AddKills(string Spec, int Kills)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("addkills: no unit" @ Spec,, 'CoopTacSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: add kills");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.KillCount += Kills;
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("addkills unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ "kills=" $ int(Unit.KillCount)
		@ "rankedup=" $ class'CoopHarness'.static.BoolStr(Unit.bRankedUp)
		@ "rankup=" $ class'CoopHarness'.static.BoolStr(class'CoopMissionReport'.static.EarnsPromotion(Unit)),, 'CoopTacSteps');
}

static function LogUnitsNow()
{
	local XComGameState_Unit Unit;

	`log("unitsnow begin",, 'CoopTacSteps');
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_XCom && Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.GetGroupMembership() != none
			&& Unit.GetMyTemplate() != none && !Unit.GetMyTemplate().bIsCosmetic)
		{
			`log("unitnow unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
				@ "tile=" $ class'CoopContentTests'.static.TileStr(Unit.TileLocation) @ "hp=" $ int(Unit.GetCurrentStat(eStat_HP))
				@ "ap=" $ Unit.ActionPoints.Length,, 'CoopTacSteps');
		}
	}
	`log("unitsnow end",, 'CoopTacSteps');
}

static function string GroupStr(XComGameState_AIGroup Group)
{
	local XComGameState_BattleData BattleData;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local string Members;

	if (Group == none)
	{
		return "none";
	}
	foreach Group.m_arrMembers(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		Members $= ((Members != "") ? "," : "") $ Ref.ObjectID $ "/" $ ((Unit != none) ? string(class'CoopOwnership'.static.OwnerOf(Unit)) : "?");
	}
	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	return Group.ObjectID @ "groupTeam=" $ class'CoopContentTests'.static.TeamStr(Group.TeamName) @ "prio=" $ Group.InitiativePriority
		@ "members=" $ Members @ "inOrder=" $ class'CoopHarness'.static.BoolStr(BattleData.PlayerTurnOrder.Find('ObjectID', Group.ObjectID) != INDEX_NONE)
		@ "runBy=" $ class'CoopTactical'.static.ControllerOfInitiative(Group) @ "removed=" $ class'CoopHarness'.static.BoolStr(Group.bRemoved);
}

static function Hit(string SourceSpec, name AbilityName, int Slot, int Index, int Contest)
{
	local XComGameState_Unit Unit;
	local int Seen;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (class'CoopContentTests'.static.UnitMatches(Unit, "ownerany:" $ Slot) && Seen++ == Index)
		{
			`log("hit" @ AbilityName @ "slot=" $ Slot @ "index=" $ Index @ "unit=" $ Unit.ObjectID,, 'CoopTacSteps');
			class'CoopContentTests'.static.UseAbility(SourceSpec, AbilityName, "unit:" $ Unit.ObjectID, Contest);
			return;
		}
	}
	`log("hit" @ AbilityName @ "slot=" $ Slot @ "index=" $ Index @ "no such soldier among" @ Seen,, 'CoopTacSteps');
}

static function LogEffects(string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;
	local XComGameState_Effect Effect;
	local StateObjectReference Ref;
	local string Names;

	History = `XCOMHISTORY;
	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("effects" @ Spec @ "no such unit",, 'CoopTacSteps');
		return;
	}
	foreach Unit.AffectedByEffects(Ref)
	{
		Effect = XComGameState_Effect(History.GetGameStateForObjectID(Ref.ObjectID));
		if (Effect != none && !Effect.bRemoved && Effect.GetX2Effect() != none)
		{
			Names $= ((Names != "") ? "," : "") $ Effect.GetX2Effect().EffectName $ ":" $ Effect.iTurnsRemaining;
		}
	}
	`log("effects" @ Spec @ "unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
		@ "team=" $ class'CoopContentTests'.static.TeamStr(Unit.GetTeam()) @ "ap=" $ Unit.ActionPoints.Length
		@ "reserve=" $ Unit.ReserveActionPoints.Length @ "list=" $ ((Names != "") ? Names : "none")
		@ "group=" $ GroupStr(Unit.GetGroupMembership()),, 'CoopTacSteps');
}

static function LogXComGroups()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_AIGroup Group;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local bool bXCom;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		bXCom = Group.TeamName == eTeam_XCom;
		foreach Group.m_arrMembers(Ref)
		{
			Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
			bXCom = bXCom || (Unit != none && Unit.GetTeam() == eTeam_XCom);
		}
		if (bXCom)
		{
			`log("xgroup" @ GroupStr(Group),, 'CoopTacSteps');
		}
	}
	// a turn order entry whose group this machine no longer has, or has removed
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	foreach BattleData.PlayerTurnOrder(Ref)
	{
		if (History.GetGameStateForObjectID(Ref.ObjectID) == none || History.GetGameStateForObjectID(Ref.ObjectID).bRemoved)
		{
			`log("xgroup order entry" @ Ref.ObjectID @ "is missing or removed",, 'CoopTacSteps');
		}
	}
}

// A tower whose ObjectID is 0 (unbound) or names no interactive object (stale) makes a state of its own the next
// time it ticks while new states are allowed (XComInteractiveLevelActor._Pristine.Tick -> GetState).
static function LogTowers()
{
	local XComGameStateHistory History;
	local XComWorldData World;
	local XComInteractiveLevelActor Tower;
	local XComGameState_InteractiveObject ObjectState;
	local array<TTile> Tiles;
	local TTile Tile;
	local string Ids, States;
	local int Unbound, Stale, i;

	History = `XCOMHISTORY;
	World = `XWORLD;
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'XComInteractiveLevelActor', Tower)
	{
		if (Tower.ActorType != Type_AdventTower)
		{
			continue;
		}
		Tile = World.GetTileCoordinatesFromPosition(Tower.Location);
		Tiles.AddItem(Tile);
		Ids $= ((Ids != "") ? "," : "") $ Tower.ObjectID;
		if (Tower.ObjectID == 0)
		{
			Unbound++;
		}
		else if (XComGameState_InteractiveObject(History.GetGameStateForObjectID(Tower.ObjectID)) == none)
		{
			Stale++;
		}
		`log("tower" @ PathName(Tower) @ "state=" $ Tower.ObjectID @ "tile=" $ Tile.X $ "," $ Tile.Y $ "," $ Tile.Z,, 'CoopTacSteps');
	}
	foreach History.IterateByClassType(class'XComGameState_InteractiveObject', ObjectState)
	{
		for (i = 0; i < Tiles.Length; i++)
		{
			if (Tiles[i] == ObjectState.TileLocation)
			{
				States $= ((States != "") ? "," : "") $ ObjectState.ObjectID;
				break;
			}
		}
	}
	`log("towers actors=" $ Tiles.Length @ "unbound=" $ Unbound @ "stale=" $ Stale @ "ids=" $ Ids @ "states=" $ States,, 'CoopTacSteps');
}

// The game reads the state of every object a visibility frame names, at that frame's index, and uses it without a null
// check (X2GameRulesetVisibilityManager.GetAllViewersOfLocation, OnNewGameState): an object listed as missing ends the
// game at its next lookup.
static function LogVisibilityCheck()
{
	local XComGameStateHistory History;
	local X2GameRulesetVisibilityManager VisMgr;
	local VisibilityInfoFrame Frame, Oldest;
	local GameRulesCache_VisibilityInfo Info;
	local array<int> Seen;
	local string Missing;
	local int ID, i;

	History = `XCOMHISTORY;
	VisMgr = `TACTICALRULES.VisibilityMgr;
	VisMgr.GetVisibilityInfoFrame(Frame);
	VisMgr.GetVisibilityInfoFrame(Oldest, 0);    // no frame is at index 0: the manager returns its first frame
	foreach Frame.VisibilityCache(Info)
	{
		for (i = 0; i < 2; i++)
		{
			ID = (i == 0) ? Info.SourceID : Info.TargetID;
			if (Seen.Find(ID) != INDEX_NONE)
			{
				continue;
			}
			Seen.AddItem(ID);
			if (History.GetGameStateForObjectID(ID, eReturnType_Reference, Frame.HistoryFrameIndex) == none)
			{
				Missing $= ((Missing != "") ? "," : "") $ ID;
			}
		}
	}
	`log("vischeck frame=" $ Frame.HistoryFrameIndex @ "oldest=" $ Oldest.HistoryFrameIndex
		@ "latest=" $ (History.GetNumGameStates() - 1) @ "objects=" $ Seen.Length @ "missing=" $ Missing,, 'CoopTacSteps');
}

function ArmInterrupt(string Source, string Target)
{
	local Object SelfObj;

	InterruptSource = Source;
	InterruptTarget = Target;
	SelfObj = self;
	if (!bInterruptArmed)
	{
		`XEVENTMGR.RegisterForEvent(SelfObj, 'UnitGroupTurnBegun', OnGroupTurnBegun, ELD_OnStateSubmitted);
	}
	bInterruptArmed = true;
	`log("interrupt armed source=" $ Source @ "target=" $ Target,, 'CoopTacSteps');
}

function EventListenerReturn OnGroupTurnBegun(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_AIGroup Group;
	local Object SelfObj;

	Group = XComGameState_AIGroup(EventData);
	if (!bInterruptArmed || Group == none || Group.TeamName != eTeam_Alien)
	{
		return ELR_NoInterrupt;
	}
	bInterruptArmed = false;
	SelfObj = self;
	`XEVENTMGR.UnRegisterFromEvent(SelfObj, 'UnitGroupTurnBegun');
	FireInterrupt(Group);
	return ELR_NoInterrupt;
}

function FireInterrupt(XComGameState_AIGroup Interrupted)
{
	local XComGameState_Unit Unit;
	local XComGameState_AIGroup Before, After;
	local XComGameState NewGameState;

	Unit = class'CoopContentTests'.static.FindUnit(InterruptSource);
	if (Unit == none)
	{
		`log("interrupt: no unit" @ InterruptSource,, 'CoopTacSteps');
		return;
	}
	Before = Unit.GetGroupMembership();
	class'CoopContentTests'.static.UseAbility(InterruptSource, 'SkirmisherInterrupt', InterruptTarget);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID));
	After = Unit.GetGroupMembership();
	if (After == none || Before == none || After.ObjectID == Before.ObjectID)
	{
		`log("interrupt: unit" @ Unit.ObjectID @ "has no group of its own after SkirmisherInterrupt (group" @ GroupStr(After) $ ")",, 'CoopTacSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Skirmisher Interrupt Initiative");
	`TACTICALRULES.InterruptInitiativeTurn(NewGameState, After.GetReference());
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("interrupt fired unit=" $ Unit.ObjectID @ "interrupts group" @ Interrupted.ObjectID @ "from group" @ Before.ObjectID
		@ "into group" @ GroupStr(XComGameState_AIGroup(`XCOMHISTORY.GetGameStateForObjectID(After.ObjectID))),, 'CoopTacSteps');
}
