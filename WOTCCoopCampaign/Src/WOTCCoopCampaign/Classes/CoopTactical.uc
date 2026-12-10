//---------------------------------------------------------------------------------------
//  FILE:    CoopTactical.uc
//  PURPOSE: Turns in missions with WOTC's own initiative code. All XCom units start in one
//           XComGameState_AIGroup.
//           Shared turns (TurnMode=Shared, the default): the XCom group stays whole and the host runs every
//           initiative; the players act in it one action at a time (CoopSharedTurn, CONTRIBUTING "Shared turns").
//           Per-player turns (TurnMode=PerPlayer): each guest's soldiers move into a group of
//           their own with InitiativePriority = host group + guest slot, so the game runs
//           host -> guest 1 -> guest 2 -> guest 3 -> aliens (only the group with initiative
//           may act). Unowned soldiers stay with the host. The host splits the group only for a
//           mission with guests (MissionHasGuests): connected at launch, or awaited over a transfer
//           or a restart (bSplitXComGroupAtStart).
//---------------------------------------------------------------------------------------
class CoopTactical extends Object config(CoopCampaign);

var config bool bSplitXComGroupAtStart;
var config bool bHandoff;                // CoopTacticalRuleset hands turns between machines
var config bool bEnterMissionWatching;   // guest: the next mission map loads in replay (set by CoopTacticalNet, cleared on entry)
var config string TurnMode;              // host: "Shared" or "PerPlayer" until the host's Mission turns button saves one

// The host's turn mode, "Shared" or "PerPlayer": the Mission turns button's saved choice (CoopHostSettings), else
// TurnMode. Shared unless the one that counts says PerPlayer.
static function string TurnModeName()
{
	local string Mode;

	Mode = class'CoopHostSettings'.default.TurnMode != "" ? class'CoopHostSettings'.default.TurnMode : default.TurnMode;
	return (Mode ~= "PerPlayer") ? "PerPlayer" : "Shared";
}

// The turn mode the host writes into a new mission's history (X2EventListener_CoopCampaign.OnTacticalBeginPlay).
static function int ConfiguredTurnMode()
{
	return (TurnModeName() ~= "Shared") ? class'XComGameState_CoopCampaign'.const.TURNS_SHARED : class'XComGameState_CoopCampaign'.const.TURNS_PER_PLAYER;
}

// The mission in play runs shared turns: the mode in the mission's history, so every machine reads the host's choice.
static function bool SharedTurns()
{
	local XComGameState_CoopCampaign Coop;

	if (!class'CoopSession'.static.InTactical())
	{
		return false;
	}
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return Coop != none && Coop.TurnMode == class'XComGameState_CoopCampaign'.const.TURNS_SHARED;
}

// Shared turns: the group was already waiting to scamper at the newest XCom turn's begin frame. The round's end
// cleared that scamper from the behaviour tree queue (TurnPhase_UnitActions.EndPhase), and a game without hand-overs
// never runs it, so the turn does not queue it again. A group that began waiting after that frame still has its scamper.
static function bool PendingAtXComTurnBegin(XComGameState_AIGroup Group)
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule Context;
	local XComGameState_Player Player;
	local XComGameState_AIGroup Before;
	local int i, StartIndex;

	History = `XCOMHISTORY;
	StartIndex = History.FindStartStateIndex();
	for (i = History.GetNumGameStates() - 1; i > StartIndex; --i)
	{
		Context = XComGameStateContext_TacticalGameRule(History.GetGameStateFromHistory(i).GetContext());
		if (Context == none || Context.GameRuleType != eGameRule_PlayerTurnBegin)
		{
			continue;
		}
		Player = XComGameState_Player(History.GetGameStateForObjectID(Context.PlayerRef.ObjectID,, i));
		if (Player == none || Player.GetTeam() != eTeam_XCom)
		{
			continue;
		}
		Before = XComGameState_AIGroup(History.GetGameStateForObjectID(Group.ObjectID,, i));
		return Before != none && Before.bPendingScamper;
	}
	return false;
}

// The base game writes the reveal data of a group (XComGameState_AIGroup.InitiateReflexMoveActivate: the instigator, the
// cause, the units whose concealment broke) into the group version it fetched earlier, in place, and the frame that
// makes the group pending (ProcessReflexMoveActivate) copies the newest version. A frame submitted in between, such as
// the group's first sighting (EnemyGroupSighted), makes a newer version, and the pending frame then carries none of the
// data: the machine that alerted the group queues its scamper from memory, and every other machine reads no instigator
// and no concealment wait. The older version still holds the data on the machine that alerted the group; it goes into
// the pending frame before the frame is submitted.
static function CarryRevealData(XComGameState NewState)
{
	local XComGameStateHistory History;
	local XComGameState_AIGroup Group, Latest, Version;

	History = `XCOMHISTORY;
	foreach NewState.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		Latest = XComGameState_AIGroup(History.GetGameStateForObjectID(Group.ObjectID));
		if (!Group.bPendingScamper || Group.RevealInstigatorUnitObjectID > 0 || Latest == none || Latest.bPendingScamper)
		{
			continue;
		}
		for (Version = Latest; Version != none; Version = XComGameState_AIGroup(Version.GetPreviousVersion()))
		{
			if (Version.RevealInstigatorUnitObjectID > 0)
			{
				Group.RevealInstigatorUnitObjectID = Version.RevealInstigatorUnitObjectID;
				Group.DelayedScamperCause = Version.DelayedScamperCause;
				Group.PreviouslyConcealedUnitObjectIDs = Version.PreviouslyConcealedUnitObjectIDs;
				`log("group" @ Group.ObjectID @ "is told to scamper: the reveal data (alerted by unit" @ Version.RevealInstigatorUnitObjectID
					$ ") of its version from frame" @ Version.GetParentGameState().HistoryIndex @ "goes into the frame, the newest version from frame"
					@ Latest.GetParentGameState().HistoryIndex @ "has none",, 'CoopHandoff');
				break;
			}
		}
	}
}

// The player slot whose machine runs an initiative entry: an XCom group belongs to the owner of
// its members, or to the host while that guest does not play (CoopRole.ControllerOf); players, alien and
// other groups to the host. With shared turns the host runs every entry.
static function int ControllerOfInitiative(XComGameState_BaseObject Entry)
{
	if (SharedTurns())
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return class'CoopRole'.static.ControllerOf(GuestOfInitiative(Entry));
}

// Host: this mission has guests, so the XCom group splits by owner at its start and soldiers go to their owner's group at
// each XCom turn (X2EventListener_CoopCampaign): guests connected at the launch (CoopLink.MissionSlots) or now, or guests
// away at a transfer or a restart whose soldiers wait for them on the new map (CoopDropWait: Carried before that map is
// up, awaited after). Without the last, a guest away at a restart left its soldiers in the host's group, which counted as
// that guest's group: the host's own turn waited for the absent guest (run 20261207-043447-test_dropwait_restart).
static function bool MissionHasGuests()
{
	return class'CoopLink'.default.MissionSlots.Length > 0 || class'CoopRole'.default.ConnectedSlots.Length > 0
		|| class'CoopDropWait'.static.AnyCarried() || class'CoopDropWait'.static.AnyAwaited();
}

// The guest whose soldiers make up an XCom group (the owner of its first guest-owned member), or the host.
static function int GuestOfInitiative(XComGameState_BaseObject Entry)
{
	local XComGameState_AIGroup Group;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;

	Group = XComGameState_AIGroup(Entry);
	if (Group == none || Group.TeamName != eTeam_XCom)
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	foreach Group.m_arrMembers(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) > class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			return class'CoopOwnership'.static.OwnerOf(Unit);
		}
	}
	return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
}

// Co-op version of X2TacticalMPGameRuleset.GameStatePlayerOrGroupIsRemote: PvP compares the
// group's team player with the local network id, which makes every XCom group "local" in co-op.
static function bool IsInitiativeRemote(XComGameState_BaseObject Entry)
{
	return ControllerOfInitiative(Entry) != class'CoopRole'.static.LocalSlot();
}

// Splits inside NewGameState (pending, not submitted). Returns the number of units moved.
static function int SplitXComGroup(XComGameState NewGameState)
{
	local XComGameStateHistory History;
	local XComGameState_AIGroup HostGroup, GuestGroup;
	local array<XComGameState_AIGroup> GuestGroups;     // index = player slot
	local XComGameState_Unit Unit;
	local array<int> MovedUnits, MovedSlots;
	local int i, Slot;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (NewGameState.GetGameStateForObjectID(Unit.ObjectID) != none)
		{
			Unit = XComGameState_Unit(NewGameState.GetGameStateForObjectID(Unit.ObjectID));
		}
		Slot = class'CoopOwnership'.static.OwnerOf(Unit);
		if (Unit.GetTeam() != eTeam_XCom || Slot <= class'XComGameState_CoopCampaign'.const.SLOT_HOST
			|| Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS || Unit.GetGroupMembership(NewGameState) == none)
		{
			continue;
		}
		if (HostGroup == none)
		{
			HostGroup = Unit.GetGroupMembership(NewGameState);
		}
		if (Unit.GetGroupMembership(NewGameState).ObjectID == HostGroup.ObjectID)
		{
			MovedUnits.AddItem(Unit.ObjectID);
			MovedSlots.AddItem(Slot);
		}
	}
	if (MovedUnits.Length == 0)
	{
		return 0;
	}
	HostGroup = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', HostGroup.ObjectID));
	GuestGroups.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	for (i = 0; i < MovedUnits.Length; i++)
	{
		Slot = MovedSlots[i];
		if (GuestGroups[Slot] == none)
		{
			GuestGroup = XComGameState_AIGroup(NewGameState.CreateNewStateObject(class'XComGameState_AIGroup'));
			GuestGroup.bProcessedScamper = true;     // as StartStateInitializeSquads does for the XCom group
			GuestGroup.TeamName = eTeam_XCom;
			GuestGroup.InitiativePriority = HostGroup.InitiativePriority + Slot;
			GuestGroups[Slot] = GuestGroup;
			`log("group for player" @ Slot @ "id=" $ GuestGroup.ObjectID @ "prio=" $ GuestGroup.InitiativePriority,, 'CoopTactical');
		}
		HostGroup.RemoveUnitFromGroup(MovedUnits[i], NewGameState);
		GuestGroups[Slot].AddUnitToGroup(MovedUnits[i], NewGameState);
	}
	`TACTICALRULES.BuildInitiativeOrder(NewGameState);
	`log("split moved=" $ MovedUnits.Length @ "hostGroup=" $ HostGroup.ObjectID,, 'CoopTactical');
	return MovedUnits.Length;
}

// Mid-mission (each XCom player turn begin, host): a soldier a guest owns that entered play after the
// split, such as an Avenger defense reinforcement (SeqAct_SpawnUnitFromAvenger picks any free soldier in
// the barracks) or a rescued soldier, sits in the group the game gave it, usually the host's. There it
// would also hand the whole host group to that guest (ControllerOfInitiative takes the first guest-owned
// member). Moves each such soldier into its owner's group: the XCom group with priority = lowest XCom
// group priority + slot, as SplitXComGroup makes it, or a new one. A soldier the host owns in a guest's group
// (the host took it back, CoopMissionAssign) moves into the host's main group, the host-priority XCom group with
// the most members. Mind-controlled soldiers are on the alien team and skipped; the game puts them back itself
// (m_arrDisplaced), and so it does with a soldier in an interrupt step's group (HeldByEffect). Returns the number
// moved.
static function int RegroupOwnedUnits(XComGameState NewGameState)
{
	local XComGameStateHistory History;
	local XComGameState_AIGroup Group, Current;
	local array<XComGameState_AIGroup> SlotGroups;   // index = player slot
	local XComGameState_Unit Unit;
	local int Slot, Moved, BasePrio, Created;

	History = `XCOMHISTORY;
	BasePrio = MaxInt;
	foreach History.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		if (Group.TeamName == eTeam_XCom && Group.InitiativePriority < BasePrio && !HoldsUnitForEffect(Group))
		{
			BasePrio = Group.InitiativePriority;
		}
	}
	if (BasePrio == MaxInt)
	{
		return 0;
	}
	SlotGroups.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	foreach History.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		Slot = Group.InitiativePriority - BasePrio;
		if (Group.TeamName != eTeam_XCom || Slot < class'XComGameState_CoopCampaign'.const.SLOT_HOST
			|| Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS || HoldsUnitForEffect(Group))
		{
			continue;
		}
		if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
		{
			if (SlotGroups[Slot] == none || Group.m_arrMembers.Length > SlotGroups[Slot].m_arrMembers.Length)
			{
				SlotGroups[Slot] = Group;
			}
		}
		else if (SlotGroups[Slot] == none)
		{
			SlotGroups[Slot] = Group;
		}
	}
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Slot = class'CoopOwnership'.static.OwnerOf(Unit);
		Current = Unit.GetGroupMembership(NewGameState);
		if (Unit.GetTeam() != eTeam_XCom || Slot < class'XComGameState_CoopCampaign'.const.SLOT_HOST
			|| Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS || Current == none
			|| !Unit.IsAlive() || Unit.bRemovedFromPlay || HeldByEffect(Unit))
		{
			continue;
		}
		// the host's soldier outside the host's groups only; MergeHostSideGroups joins the host's groups
		if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST
			&& (SlotGroups[Slot] == none || Current.InitiativePriority == BasePrio))
		{
			continue;
		}
		if (SlotGroups[Slot] != none && Current.ObjectID == SlotGroups[Slot].ObjectID)
		{
			continue;
		}
		if (SlotGroups[Slot] == none)
		{
			SlotGroups[Slot] = XComGameState_AIGroup(NewGameState.CreateNewStateObject(class'XComGameState_AIGroup'));
			SlotGroups[Slot].bProcessedScamper = true;
			// the turn's start cleared the flag on the groups that existed (X2TacticalGameRuleset.ResetHitCountersOnPlayerTurnBegin);
			// left false, the game treats this group's turn as an interrupted one and gives its soldiers no action points
			SlotGroups[Slot].bSummoningSicknessCleared = true;
			SlotGroups[Slot].TeamName = eTeam_XCom;
			SlotGroups[Slot].InitiativePriority = BasePrio + Slot;
			Created++;
		}
		else
		{
			SlotGroups[Slot] = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', SlotGroups[Slot].ObjectID));
		}
		Current = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Current.ObjectID));
		Current.RemoveUnitFromGroup(Unit.ObjectID, NewGameState);
		SlotGroups[Slot].AddUnitToGroup(Unit.ObjectID, NewGameState);
		Moved++;
		`log("regroup unit=" $ Unit.ObjectID @ "owner=" $ Slot @ "from=" $ Current.ObjectID @ "to=" $ SlotGroups[Slot].ObjectID,, 'CoopTactical');
	}
	Created += MergeHostSideGroups(NewGameState, BasePrio, Moved);
	if (Created > 0)
	{
		`TACTICALRULES.BuildInitiativeOrder(NewGameState);
	}
	return Moved;
}

// X2Effect_SkirmisherInterrupt and X2Effect_Battlelord give a unit an interrupt step: they move it into a
// one-member group of their own, record the group it came from in a unit value, and as they end they delete
// whatever group the unit is in and put it back into the recorded one. A regroup in between would leave it in
// a group the removal then deletes (an owner's main group). True while such an effect holds the unit.
static function bool HeldByEffect(XComGameState_Unit Unit)
{
	local UnitValue Value;

	return Unit != none && (Unit.GetUnitValue('SkirmisherInterruptOriginalGroup', Value) || Unit.GetUnitValue('BattlelordOriginalGroup', Value));
}

static function bool HoldsUnitForEffect(XComGameState_AIGroup Group)
{
	local StateObjectReference Ref;

	foreach Group.m_arrMembers(Ref)
	{
		if (HeldByEffect(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID))))
		{
			return true;
		}
	}
	return false;
}

// Shared turns, each XCom player turn begin (host): every XCom unit acts in one group, so a soldier that joined
// in another XCom group (a reinforcement, a rescued soldier, a unit the DropUnit cheat makes) moves into the
// main one, the XCom group with the most members. A group that holds a unit for an interrupt step is left alone
// (HeldByEffect). Returns the number moved.
static function int MergeXComGroups(XComGameState NewGameState)
{
	local XComGameState_AIGroup Group, Main;
	local array<XComGameState_AIGroup> Others;
	local StateObjectReference Ref;
	local array<StateObjectReference> Members;
	local int Moved;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		if (Group.TeamName != eTeam_XCom || Group.bRemoved || HoldsUnitForEffect(Group))
		{
			continue;
		}
		if (Main == none || Group.m_arrMembers.Length > Main.m_arrMembers.Length)
		{
			if (Main != none)
			{
				Others.AddItem(Main);
			}
			Main = Group;
		}
		else
		{
			Others.AddItem(Group);
		}
	}
	foreach Others(Group)
	{
		if (Group.m_arrMembers.Length == 0)
		{
			continue;
		}
		Main = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Main.ObjectID));
		Group = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Group.ObjectID));
		Members = Group.m_arrMembers;
		foreach Members(Ref)
		{
			Group.RemoveUnitFromGroup(Ref.ObjectID, NewGameState);
			Main.AddUnitToGroup(Ref.ObjectID, NewGameState);
			Moved++;
			`log("shared turns: unit=" $ Ref.ObjectID @ "into the XCom group: from=" $ Group.ObjectID @ "to=" $ Main.ObjectID,, 'CoopTactical');
		}
	}
	return Moved;
}

// A unit with no owner (or the host's) that joins XCOM mid-mission can come in its own XCom group with the host's
// priority (seen with the DropUnit cheat, joinxcom 2026-11-17): the host then had a second turn step for it, and in
// its first step the unit had no action points. As in single player all of the host's units act in one turn: move
// them into the host's main group (the host-priority XCom group with the most members). Returns the groups emptied.
// A group that holds a unit for an interrupt step is left alone (HeldByEffect).
static function int MergeHostSideGroups(XComGameState NewGameState, int BasePrio, out int Moved)
{
	local XComGameState_AIGroup Group, Main, Other;
	local XComGameState_Unit Unit;
	local array<XComGameState_AIGroup> Others;
	local StateObjectReference Ref;
	local array<StateObjectReference> Members;
	local int Emptied, Slot;
	local bool bAllHostSide;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		if (NewGameState.GetGameStateForObjectID(Group.ObjectID) != none)
		{
			Group = XComGameState_AIGroup(NewGameState.GetGameStateForObjectID(Group.ObjectID));
		}
		if (Group.TeamName != eTeam_XCom || Group.InitiativePriority != BasePrio || HoldsUnitForEffect(Group))
		{
			continue;
		}
		if (Main == none || Group.m_arrMembers.Length > Main.m_arrMembers.Length)
		{
			if (Main != none)
			{
				Others.AddItem(Main);
			}
			Main = Group;
		}
		else
		{
			Others.AddItem(Group);
		}
	}
	foreach Others(Other)
	{
		if (Other.m_arrMembers.Length == 0)
		{
			continue;
		}
		bAllHostSide = true;
		foreach Other.m_arrMembers(Ref)
		{
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			Slot = (Unit != none) ? class'CoopOwnership'.static.OwnerOf(Unit) : class'CoopOwnership'.const.NO_OWNER;
			if (Slot != class'CoopOwnership'.const.NO_OWNER && Slot != class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			{
				bAllHostSide = false;
			}
		}
		if (!bAllHostSide)
		{
			continue;
		}
		Main = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Main.ObjectID));
		Other = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Other.ObjectID));
		Members = Other.m_arrMembers;
		foreach Members(Ref)
		{
			Other.RemoveUnitFromGroup(Ref.ObjectID, NewGameState);
			Main.AddUnitToGroup(Ref.ObjectID, NewGameState);
			Moved++;
			`log("regroup unit=" $ Ref.ObjectID @ "into the host's group: from=" $ Other.ObjectID @ "to=" $ Main.ObjectID,, 'CoopTactical');
		}
		Emptied++;
	}
	return Emptied;
}

defaultproperties
{
	TurnMode="Shared"
}
