//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalSteps.uc
//  PURPOSE: Harness commands for mission turns that leave a unit's usual group (tests/test_tactical.py): the
//           Skirmisher's interrupt step, what a unit carries (effects, group), the abilities a mind-controlled soldier
//           uses (@mcwatch), and an ability's hit chance as the HUD reads it (@hitchance, tests/test_shared.py). Harm,
//           kills and captures for the mission summary (tests/test_debrief.py), the kill of every enemy
//           (@killenemies), action points for the units of a spec (@giveap), and how this machine shows units that
//           are dead, bleeding out or removed from play (@deadpose, tests/test_restart.py). Unit specs as in
//           CoopContentTests. Result lines use the 'CoopTacSteps' tag.
//---------------------------------------------------------------------------------------
class CoopTacticalSteps extends Actor;

var string InterruptSource, InterruptTarget;
var bool bInterruptArmed, bMindControlWatch;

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
	else if (Left(Cmd, 10) ~= "hitchance ")
	{
		// "@hitchance SRC ABILITY TGT": the hit chance of SRC's ABILITY on TGT as the HUD reads it, with the class of the
		// ability's to-hit calc and whether that calc counts the game as a co-op multiplayer game (HitChanceLine)
		Args = SplitString(Mid(Cmd, 10), " ", true);
		if (Args.Length < 3)
		{
			`log("hitchance: needs SRC ABILITY TGT",, 'CoopTacSteps');
		}
		else
		{
			LogHitChance(Args[0], name(Args[1]), Args[2]);
		}
	}
	else if (Cmd ~= "mcwatch")
	{
		// "@mcwatch" (the machine that runs the aliens' turns): from now on, on this map, each ability a soldier with an
		// owner uses while it is on another side than XCom's, as a mind-controlled soldier is (OwnedUseLine)
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).ArmMindControlWatch();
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
	else if (Cmd ~= "deadpose")
	{
		// "@deadpose": every unit that is dead, bleeding out or removed from play, with what its visualizer shows, then
		// one summary line (LogDeadPose)
		LogDeadPose();
	}
	else if (Left(Cmd, 7) ~= "damage ")
	{
		// "@damage SPEC N": N damage to that unit, as the DamageUnit cheat does
		Args = SplitString(Mid(Cmd, 7), " ", true);
		if (Args.Length < 2)
		{
			`log("damage: needs SPEC N",, 'CoopTacSteps');
		}
		else
		{
			Damage(Args[0], int(Args[1]));
		}
	}
	else if (Left(Cmd, 6) ~= "sethp ")
	{
		// "@sethp SPEC N": that unit's health and maximum health become N, as the SetHP cheat does for the unit nearest the
		// cursor; a unit a test needs alive through the aliens' turns survives their shots
		Args = SplitString(Mid(Cmd, 6), " ", true);
		if (Args.Length < 2)
		{
			`log("sethp: needs SPEC N",, 'CoopTacSteps');
		}
		else
		{
			SetHealth(Args[0], int(Args[1]));
		}
	}
	else if (Left(Cmd, 5) ~= "kill ")
	{
		// "@kill SPEC [BY]": that unit dies, with no bleeding out; BY (a unit spec) gets the kill on its record
		Args = SplitString(Mid(Cmd, 5), " ", true);
		Kill(Args[0], Args.Length > 1 ? Args[1] : "");
	}
	else if (Cmd ~= "killenemies")
	{
		// "@killenemies": every living enemy dies as @kill kills it (KillEnemies)
		KillEnemies();
	}
	else if (Left(Cmd, 7) ~= "giveap ")
	{
		// "@giveap SPEC N": N standard action points to each unit matching SPEC, as the GiveActionPoints cheat gives them
		// to one unit. Between @goobj steps, the unit that walks to the objective has points again whichever it is
		Args = SplitString(Mid(Cmd, 7), " ", true);
		GiveActionPoints(Args[0], Args.Length > 1 ? int(Args[1]) : 1);
	}
	else if (Left(Cmd, 8) ~= "capture ")
	{
		// "@capture SPEC": that soldier is captured, as the mission's capture of the squad left on the map does
		// (SeqAct_CaptureRemainingXCom)
		Capture(Mid(Cmd, 8));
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
		@ "dead=" $ class'CoopFormat'.static.BoolStr(Unit.IsDead()),, 'CoopTacSteps');
}

static function SetHealth(string Spec, int Health)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("sethp: no unit" @ Spec,, 'CoopTacSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: set health");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.SetBaseMaxStat(eStat_HP, Health);
	Unit.SetCurrentStat(eStat_HP, Health);
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("sethp unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ "hp=" $ int(Unit.GetCurrentStat(eStat_HP))
		$ "/" $ int(Unit.GetMaxStat(eStat_HP)),, 'CoopTacSteps');
}

// The unit takes damage for its health and shields from BySpec's unit (none: from nobody), with no bleeding out: the
// death credits the killer as a shot's would (XComGameState_Unit.OnUnitDied: KilledUnits, the kill's XP event)
static function Kill(string Spec, string BySpec)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit, Killer;
	local X2Effect_ApplyWeaponDamage DamageEffect;
	local EffectAppliedData ApplyData;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (BySpec != "")
	{
		Killer = class'CoopContentTests'.static.FindUnit(BySpec);
	}
	if (Unit == none || (BySpec != "" && Killer == none))
	{
		`log("kill: no unit" @ (Unit == none ? Spec : BySpec),, 'CoopTacSteps');
		return;
	}
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, class'XComGameStateContext_AreaDamage'.static.CreateXComGameStateContext());
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	DamageEffect = new class'X2Effect_ApplyWeaponDamage';
	ApplyData.AbilityResultContext.HitResult = eHit_Success;
	ApplyData.TargetStateObjectRef = Unit.GetReference();
	if (Killer != none)
	{
		ApplyData.SourceStateObjectRef = Killer.GetReference();
	}
	Unit.TakeEffectDamage(DamageEffect, int(Unit.GetCurrentStat(eStat_HP) + Unit.GetCurrentStat(eStat_ShieldHP)) + 1, 0, 0,
		ApplyData, NewGameState, false, false, true);
	`TACTICALRULES.SubmitGameState(NewGameState);
	if (Killer != none)
	{
		Killer = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Killer.ObjectID));
	}
	`log("kill unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
		@ "dead=" $ class'CoopFormat'.static.BoolStr(Unit.IsDead()) @ "by=" $ (Killer == none ? 0 : Killer.ObjectID)
		@ "kills=" $ (Killer == none ? 0 : Killer.GetNumKills()),, 'CoopTacSteps');
}

// A unit of the aliens' or the Lost's team, not a cosmetic unit
static function bool IsEnemy(XComGameState_Unit Unit)
{
	return Unit.GetMyTemplate() != none && !Unit.GetMyTemplate().bIsCosmetic
		&& (Unit.GetTeam() == eTeam_Alien || Unit.GetTeam() == eTeam_TheLost);
}

// Each enemy (IsEnemy) first, with what the KillAllAIs cheat reads of it: a living unit with an AI controller
// (ControllingPlayerIsAI, IsAlive). Then each living one dies as Kill kills it, one frame each, through the damage path
// of a shot: XComGameState_Unit.TakeDamage calls OnUnitDied, which triggers 'UnitDied'. The mission's Kismet hears of
// a death only through that event: KismetGameRulesetEventObserver.CheckForDeadUnits fires SeqEvent_OnUnitKilled, and
// once the last unit of a team is down, SeqEvent_TeamHasNoPlayableUnitsRemaining. The KillAllAIs cheat sets the units'
// health to 0 in a change frame and triggers no event.
static function KillEnemies()
{
	local XComGameState_Unit Unit;
	local array<int> Living;
	local int UnitID, Dead;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!IsEnemy(Unit))
		{
			continue;
		}
		`log("killenemies unit=" $ Unit.ObjectID @ "template=" $ Unit.GetMyTemplateName()
			@ "team=" $ class'CoopContentTests'.static.TeamStr(Unit.GetTeam()) @ "alive=" $ class'CoopFormat'.static.BoolStr(Unit.IsAlive())
			@ "removed=" $ class'CoopFormat'.static.BoolStr(Unit.bRemovedFromPlay)
			@ "ai=" $ class'CoopFormat'.static.BoolStr(Unit.ControllingPlayerIsAI()),, 'CoopTacSteps');
		if (Unit.IsAlive() && !Unit.bRemovedFromPlay)
		{
			Living.AddItem(Unit.ObjectID);
		}
	}
	foreach Living(UnitID)
	{
		Kill("unit:" $ UnitID, "");
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
		Dead += Unit.IsDead() ? 1 : 0;
	}
	`log("killenemies living=" $ Living.Length @ "dead=" $ Dead,, 'CoopTacSteps');
}

static function GiveActionPoints(string Spec, int Points)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local string Given;
	local int i;

	History = `XCOMHISTORY;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: give action points");
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!class'CoopContentTests'.static.UnitMatches(Unit, Spec))
		{
			continue;
		}
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
		for (i = 0; i < Points; i++)
		{
			Unit.ActionPoints.AddItem(class'X2CharacterTemplateManager'.default.StandardActionPoint);
		}
		Given @= Unit.ObjectID $ ":" $ Unit.ActionPoints.Length;
	}
	if (Given == "")
	{
		History.CleanupPendingGameState(NewGameState);
		`log("giveap: no unit" @ Spec,, 'CoopTacSteps');
		return;
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	// unit:points it has now, for each unit
	`log("giveap" @ Spec @ "points=" $ Points @ "units:" $ Given,, 'CoopTacSteps');
}

static function Capture(string Spec)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("capture: no unit" @ Spec,, 'CoopTacSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: capture");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.bCaptured = true;
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("capture unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit),, 'CoopTacSteps');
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
				@ "tile=" $ class'CoopFormat'.static.TileStr(Unit.TileLocation) @ "hp=" $ int(Unit.GetCurrentStat(eStat_HP))
				@ "ap=" $ Unit.ActionPoints.Length,, 'CoopTacSteps');
		}
	}
	`log("unitsnow end",, 'CoopTacSteps');
}

// What this machine shows of each unit that is down (dead, bleeding out, unconscious) or removed from play: "lying" (its
// pawn played a death, as the unit died on screen or as a load lays a dead unit down: XComUnitPawn.PlayDying,
// DelayPlayDyingOnLoad), "standing" (none of that), "carried" (a body another unit carries), "hidden" or "shown" (a
// removed unit) and "novisual" (no visualizer). A guest that joins a running mission lays its dead units down during
// the load (CoopTacticalRuleset LoadTacticalGame.SyncVisualizationMgr).
static function LogDeadPose()
{
	local XComGameState_Unit Unit;
	local XGUnit Visualizer;
	local XComUnitPawn Pawn;
	local string Shows;
	local int Down, Lying, Standing, Carried, NoVisual, Removed, Hidden;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetMyTemplate() == none || Unit.GetMyTemplate().bIsCosmetic || (Unit.IsAlive() && !Unit.IsIncapacitated() && !Unit.bRemovedFromPlay))
		{
			continue;
		}
		Visualizer = XGUnit(Unit.GetVisualizer());
		Pawn = (Visualizer != none) ? Visualizer.GetPawn() : none;
		if (Unit.bRemovedFromPlay)
		{
			Removed++;
			if (Pawn == none || Pawn.bHidden || !Visualizer.IsVisible())
			{
				Hidden++;
				Shows = "hidden";
			}
			else
			{
				Shows = "shown";
			}
		}
		else
		{
			Down++;
			if (Pawn == none)
			{
				NoVisual++;
				Shows = "novisual";
			}
			else if (Unit.GetUnitAffectedByEffectState(class'X2AbilityTemplateManager'.default.BeingCarriedEffectName) != none)
			{
				Carried++;
				Shows = "carried";
			}
			else if (Pawn.bPlayedDeath || Pawn.bProcessingDeathOnLoad || !Visualizer.GetIsAliveInVisualizer())
			{
				Lying++;
				Shows = "lying";
			}
			else
			{
				Standing++;
				Shows = "standing";
			}
		}
		`log("deadpose unit=" $ Unit.ObjectID @ "template=" $ Unit.GetMyTemplateName()
			@ "team=" $ class'CoopContentTests'.static.TeamStr(Unit.GetTeam()) @ "dead=" $ class'CoopFormat'.static.BoolStr(Unit.IsDead())
			@ "removed=" $ class'CoopFormat'.static.BoolStr(Unit.bRemovedFromPlay)
			@ "pawn=" $ ((Pawn != none) ? string(Pawn.GetStateName()) : "none")
			@ "played=" $ class'CoopFormat'.static.BoolStr(Pawn != none && Pawn.bPlayedDeath)
			@ "loaddeath=" $ class'CoopFormat'.static.BoolStr(Pawn != none && Pawn.bProcessingDeathOnLoad)
			@ "alivevis=" $ class'CoopFormat'.static.BoolStr(Visualizer != none && Visualizer.GetIsAliveInVisualizer())
			@ "shows=" $ Shows,, 'CoopTacSteps');
	}
	`log("deadpose summary down=" $ Down @ "lying=" $ Lying @ "standing=" $ Standing @ "carried=" $ Carried
		@ "novisual=" $ NoVisual @ "removed=" $ Removed @ "hidden=" $ Hidden,, 'CoopTacSteps');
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
		@ "members=" $ Members @ "inOrder=" $ class'CoopFormat'.static.BoolStr(BattleData.PlayerTurnOrder.Find('ObjectID', Group.ObjectID) != INDEX_NONE)
		@ "runBy=" $ class'CoopTactical'.static.ControllerOfInitiative(Group) @ "removed=" $ class'CoopFormat'.static.BoolStr(Group.bRemoved);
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

static function LogHitChance(string SourceSpec, name AbilityName, string TargetSpec)
{
	local XComGameState_Unit Source, Target;
	local XComGameState_Ability Ability;

	Source = class'CoopContentTests'.static.FindUnit(SourceSpec);
	Target = class'CoopContentTests'.static.FindUnit(TargetSpec);
	if (Source != none)
	{
		Ability = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Source.FindAbility(AbilityName).ObjectID));
	}
	if (Ability == none || Target == none)
	{
		`log("hitchance failed: source=" $ SourceSpec $ "/" $ (Source != none) @ "ability=" $ AbilityName $ "/" $ (Ability != none)
			@ "target=" $ TargetSpec $ "/" $ (Target != none),, 'CoopTacSteps');
		return;
	}
	`log(HitChanceLine(Ability, Target),, 'CoopTacSteps');
}

// "hitchance ABILITY source=ID target=ID TEMPLATE calc=CLASS coopmp=B hit=N lancebase=N mods=REASON:N,...": the chance
// the HUD shows for Ability on Target (XComGameState_Ability.GetShotBreakdown runs the template's to-hit calc), the
// calc's class, CoopRules.CoopMP (a co-op multiplayer game, where X2AbilityToHitCalc_StasisLance gives 0 and the co-op
// calc the single-player chance), Skulljack's single-player chance (X2AbilityToHitCalc_StasisLance.BASE_CHANCE) and
// the breakdown's modifiers
static function string HitChanceLine(XComGameState_Ability Ability, XComGameState_Unit Target)
{
	local X2AbilityToHitCalc HitCalc;
	local AvailableTarget Avail;
	local ShotBreakdown Breakdown;
	local string Mods, CalcName;
	local int i, Hit;

	Avail.PrimaryTarget = Target.GetReference();
	Hit = Ability.GetShotBreakdown(Avail, Breakdown);
	for (i = 0; i < Breakdown.Modifiers.Length; i++)
	{
		Mods $= ((Mods != "") ? "," : "") $ Breakdown.Modifiers[i].Reason $ ":" $ Breakdown.Modifiers[i].Value;
	}
	CalcName = "none";
	HitCalc = Ability.GetMyTemplate().AbilityToHitCalc;
	if (HitCalc != none)
	{
		CalcName = string(HitCalc.Class.Name);
	}
	return "hitchance" @ Ability.GetMyTemplateName() @ "source=" $ Ability.OwnerStateObject.ObjectID @ "target=" $ Target.ObjectID
		@ Target.GetMyTemplateName() @ "calc=" $ CalcName @ "coopmp=" $ class'CoopFormat'.static.BoolStr(class'CoopRules'.static.CoopMP())
		@ "hit=" $ Hit @ "lancebase=" $ class'X2AbilityToHitCalc_StasisLance'.default.BASE_CHANCE @ "mods=" $ ((Mods != "") ? Mods : "none");
}

// "mcwatch: unit=ID used ABILITY owner=P team=T group=ID groupTeam=T turn=T": the source of Context is a soldier with an
// owner on another side than XCom's (mind-controlled), with its group now and TurnTeam, the side whose turn it is; ""
// for any other source
static function string OwnedUseLine(XComGameStateContext_Ability Context, ETeam TurnTeam)
{
	local XComGameState_Unit Unit;
	local XComGameState_AIGroup Group;
	local string GroupID, GroupTeam;
	local int UnitOwner;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.SourceObject.ObjectID));
	if (Unit == none)
	{
		return "";
	}
	UnitOwner = class'CoopOwnership'.static.OwnerOf(Unit);
	if (UnitOwner == class'CoopOwnership'.const.NO_OWNER || Unit.GetTeam() == eTeam_XCom)
	{
		return "";
	}
	GroupID = "none";
	GroupTeam = "none";
	Group = Unit.GetGroupMembership();
	if (Group != none)
	{
		GroupID = string(Group.ObjectID);
		GroupTeam = class'CoopContentTests'.static.TeamStr(Group.TeamName);
	}
	return "mcwatch: unit=" $ Unit.ObjectID @ "used" @ Context.InputContext.AbilityTemplateName @ "owner=" $ UnitOwner
		@ "team=" $ class'CoopContentTests'.static.TeamStr(Unit.GetTeam()) @ "group=" $ GroupID @ "groupTeam=" $ GroupTeam
		@ "turn=" $ class'CoopContentTests'.static.TeamStr(TurnTeam);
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

function ArmMindControlWatch()
{
	local Object SelfObj;

	SelfObj = self;
	if (!bMindControlWatch)
	{
		`XEVENTMGR.RegisterForEvent(SelfObj, 'AbilityActivated', OnWatchedAbility, ELD_OnStateSubmitted);
	}
	bMindControlWatch = true;
	`log("mcwatch armed",, 'CoopTacSteps');
}

function EventListenerReturn OnWatchedAbility(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameStateContext_Ability Context;
	local XComGameState_Player Player;
	local ETeam TurnTeam;
	local string Line;

	Context = (GameState != none) ? XComGameStateContext_Ability(GameState.GetContext()) : none;
	if (Context == none)
	{
		return ELR_NoInterrupt;
	}
	TurnTeam = eTeam_None;
	Player = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(`TACTICALRULES.GetCachedUnitActionPlayerRef().ObjectID));
	if (Player != none)
	{
		TurnTeam = Player.GetTeam();
	}
	Line = OwnedUseLine(Context, TurnTeam);
	if (Line != "")
	{
		`log(Line,, 'CoopTacSteps');
	}
	return ELR_NoInterrupt;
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
