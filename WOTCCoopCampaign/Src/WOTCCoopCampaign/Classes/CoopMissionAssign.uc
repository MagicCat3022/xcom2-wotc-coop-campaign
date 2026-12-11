//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionAssign.uc
//  PURPOSE: Host, in a mission: the soldiers the host hands to another player in Escape > Co-op > Assign soldiers.
//           A pick is a request on this map, one per soldier, and the latest pick counts; picking the soldier's owner
//           again cancels it. The requests take effect at the begin of the next XCOM turn, before the squad split and
//           the regroup (X2EventListener_CoopCampaign.OnPlayerTurnBegun), in one frame that writes each soldier's owner
//           (CoopOwnership), so nothing moves while a soldier acts and no soldier gets action points twice. The owner
//           stays on the soldier after the mission, as a Squad Select Give does. A story unit the game replaces after
//           the mission (the Lost and Abandoned heroes) keeps it only while it is in play.
//           Each request is checked again at that turn's begin, and once a second until then: a request whose soldier
//           died, left play or left XCOM's control, or whose player is not in the mission, is dropped with a toast.
//           One actor per map holds the requests: a map change (a load, a restart, a transfer) ends them with it.
//           Only the host's game has one; nothing goes over the network until the frame.
//---------------------------------------------------------------------------------------
class CoopMissionAssign extends Actor;

const PRUNE_SECONDS = 1.0;

var array<int> PendingUnits;   // the soldiers with a request
var array<int> PendingSlots;   // the player of each request, in the same order

// The host plays a co-op mission.
static function bool CanAssign()
{
	return class'CoopRole'.static.IsHost() && class'CoopRole'.static.CoopActive() && class'CoopSession'.static.InTactical();
}

// A soldier of the XCom team that is in play: the actual Lost and Abandoned heroes included (their templates are
// soldier templates). The players move every XCom unit; a mind-controlled soldier is on its controller's team while
// the control lasts. IsPlayerControlled is not used: it reads the local tactical controller.
static function bool CanAssignUnit(XComGameState_Unit Unit)
{
	return UnitWhy(Unit) == "";
}

// The host, or a guest that is connected and watches the mission.
static function bool CanAssignTo(int Slot)
{
	return SlotWhy(Slot) == "";
}

// The player a valid request for the soldier names, -1 when it has none.
static function int PendingOwner(int UnitID)
{
	local CoopMissionAssign Assign;
	local int i;

	Assign = Holder();
	i = (Assign != none) ? Assign.PendingUnits.Find(UnitID) : INDEX_NONE;
	if (i == INDEX_NONE || StaleWhy(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)), Assign.PendingSlots[i]) != "")
	{
		return class'CoopOwnership'.const.NO_OWNER;
	}
	return Assign.PendingSlots[i];
}

// The host picks player Slot for the soldier. True when the request is recorded, or when the pick names the soldier's
// owner and cancels its request; false when nothing changes.
static function bool Queue(int UnitID, int Slot)
{
	local XComGameState_Unit Unit;
	local CoopMissionAssign Assign;
	local string Why;
	local int i;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (!CanAssign())
	{
		Why = "only the host assigns soldiers, in a co-op mission";
	}
	else
	{
		Why = StaleWhy(Unit, Slot);
	}
	if (Why != "")
	{
		`log("mission assign: refused unit" @ UnitID @ "-> player" @ Slot $ ":" @ Why,, 'CoopHost');
		return false;
	}
	Assign = Holder(true);
	i = Assign.PendingUnits.Find(UnitID);
	if (Slot == CurrentOwner(Unit))
	{
		if (i == INDEX_NONE)
		{
			`log("mission assign: unit" @ UnitID @ "is player" @ Slot $ "'s already, nothing to do",, 'CoopHost');
			return false;
		}
		Assign.Forget(i);
		`log("mission assign: unit" @ UnitID @ "stays with player" @ Slot $ ", its request is canceled",, 'CoopHost');
		return true;
	}
	if (i == INDEX_NONE)
	{
		Assign.PendingUnits.AddItem(UnitID);
		Assign.PendingSlots.AddItem(Slot);
	}
	else
	{
		Assign.PendingSlots[i] = Slot;
	}
	`log("mission assign: unit" @ UnitID @ class'CoopSquadSplit'.static.SoldierName(Unit) @ "-> player" @ Slot @ "at the next XCOM turn",, 'CoopHost');
	return true;
}

// Host, at the begin of an XCOM turn: each valid request becomes its soldier's owner in NewGameState; the others are
// dropped with a toast. A soldier an interrupt step holds (CoopTactical.HeldByEffect) keeps its request for the next
// turn: the regroup leaves such a soldier where it is. Every player reads who plays whom from now. Returns the
// soldiers given.
static function int Apply(XComGameState NewGameState)
{
	local CoopMissionAssign Assign;
	local XComGameState_Unit Unit;
	local array<int> Players;
	local array<string> Lines;
	local string Why, Text;
	local int i, Slot, At, Count;

	Assign = Holder();
	if (Assign == none)
	{
		return 0;
	}
	i = 0;
	while (i < Assign.PendingUnits.Length)
	{
		Slot = Assign.PendingSlots[i];
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Assign.PendingUnits[i]));
		Why = StaleWhy(Unit, Slot);
		if (Why != "")
		{
			Assign.Drop(i, Unit, Slot, Why);
			continue;
		}
		if (class'CoopTactical'.static.HeldByEffect(Unit))
		{
			`log("mission assign: unit" @ Unit.ObjectID @ "is in an interrupt step; it goes to player" @ Slot @ "at the next XCOM turn",, 'CoopHost');
			i++;
			continue;
		}
		Assign.Forget(i);
		if (Slot == CurrentOwner(Unit))
		{
			continue;
		}
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
		class'CoopOwnership'.static.SetOwner(Unit, Slot);
		Count++;
		At = Players.Find(Slot);
		if (At == INDEX_NONE)
		{
			At = Players.Length;
			Players.AddItem(Slot);
			Lines.AddItem("");
		}
		Lines[At] $= (Lines[At] == "" ? "" : ", ") $ class'CoopSquadSplit'.static.SoldierName(Unit);
		`log("mission assign: soldier" @ Unit.ObjectID @ class'CoopSquadSplit'.static.SoldierName(Unit) @ "-> player" @ Slot,, 'CoopHost');
	}
	if (Count == 0)
	{
		return 0;
	}
	for (i = 0; i < Players.Length; i++)
	{
		Text $= (Text == "" ? "" : " ") $ class'CoopRoster'.static.ShortName(Players[i]) @ "plays" @ Lines[i] $ ".";
	}
	`log("mission assign:" @ Count @ "soldiers change players at this XCOM turn",, 'CoopHost');
	class'CoopDropWait'.static.NoteSquadSplit("Soldiers assigned: " $ Text);
	return Count;
}

// The owner a pick is compared with: a soldier nobody owns is the host's (CoopSharedTurn.ControllerOfUnit).
static function int CurrentOwner(XComGameState_Unit Unit)
{
	local int UnitOwner;

	UnitOwner = class'CoopOwnership'.static.OwnerOf(Unit);
	return (UnitOwner == class'CoopOwnership'.const.NO_OWNER) ? class'XComGameState_CoopCampaign'.const.SLOT_HOST : UnitOwner;
}

// Why the soldier cannot change players, "" when it can.
static function string UnitWhy(XComGameState_Unit Unit)
{
	if (Unit == none)
	{
		return "no such unit";
	}
	if (!Unit.IsSoldier())
	{
		return "unit" @ Unit.ObjectID @ Unit.GetMyTemplateName() @ "is no soldier";
	}
	if (Unit.GetTeam() != eTeam_XCom)
	{
		return "unit" @ Unit.ObjectID @ "is not under XCOM's control (team=" $ Unit.GetTeam() $ ")";
	}
	if (!Unit.IsAlive())
	{
		return "unit" @ Unit.ObjectID @ "is dead";
	}
	if (Unit.bRemovedFromPlay)
	{
		return "unit" @ Unit.ObjectID @ "is out of play (evacuated, captured or not in play yet)";
	}
	return "";
}

// Why player Slot cannot take a soldier, "" when it can.
static function string SlotWhy(int Slot)
{
	if (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST)
	{
		return "";
	}
	if (Slot < class'XComGameState_CoopCampaign'.const.SLOT_GUEST || Slot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS)
	{
		return "no player" @ Slot;
	}
	if (class'CoopRole'.default.ConnectedSlots.Find(Slot) == INDEX_NONE)
	{
		return "player" @ Slot @ "is not connected";
	}
	if (class'CoopRole'.default.ClosedSlots.Find(Slot) != INDEX_NONE)
	{
		return "player" @ Slot $ "'s connection closed";
	}
	if (Slot >= class'CoopDropWait'.default.Watching.Length || class'CoopDropWait'.default.Watching[Slot] == 0)
	{
		return "player" @ Slot @ "does not watch the mission";
	}
	if (Slot < class'CoopRoster'.default.LoadingFlags.Length && class'CoopRoster'.default.LoadingFlags[Slot] != 0)
	{
		return "player" @ Slot @ "loads a map";
	}
	return "";
}

static function string StaleWhy(XComGameState_Unit Unit, int Slot)
{
	local string Why;

	Why = UnitWhy(Unit);
	return (Why != "") ? Why : SlotWhy(Slot);
}

// The map's request holder; with bCreate, a new one when the map has none.
static function CoopMissionAssign Holder(optional bool bCreate)
{
	local WorldInfo WI;
	local CoopMissionAssign Assign;

	WI = class'WorldInfo'.static.GetWorldInfo();
	foreach WI.DynamicActors(class'CoopMissionAssign', Assign)
	{
		return Assign;
	}
	if (!bCreate)
	{
		return none;
	}
	Assign = WI.Spawn(class'CoopMissionAssign');
	Assign.SetTimer(PRUNE_SECONDS, true, nameof(Prune));
	return Assign;
}

function Forget(int i)
{
	PendingUnits.Remove(i, 1);
	PendingSlots.Remove(i, 1);
}

// Request i goes; the host reads why.
function Drop(int i, XComGameState_Unit Unit, int Slot, string Why)
{
	local string SoldierText, PlayerText;

	`log("mission assign: dropped unit" @ PendingUnits[i] @ "-> player" @ Slot $ ":" @ Why,, 'CoopHost');
	Forget(i);
	PlayerText = class'CoopRoster'.static.ShortName(Slot);
	if (Unit == none)
	{
		class'CoopRoster'.static.Toast("A soldier left the mission. The assignment to" @ PlayerText @ "is canceled.");
		return;
	}
	SoldierText = class'CoopSquadSplit'.static.SoldierName(Unit);
	if (!Unit.IsAlive())
	{
		class'CoopRoster'.static.Toast(SoldierText @ "died. The assignment to" @ PlayerText @ "is canceled.");
	}
	else if (Unit.bRemovedFromPlay)
	{
		class'CoopRoster'.static.Toast(SoldierText @ "left the mission. The assignment to" @ PlayerText @ "is canceled.");
	}
	else if (UnitWhy(Unit) != "")
	{
		class'CoopRoster'.static.Toast(SoldierText @ "is not under XCOM's control. The assignment to" @ PlayerText @ "is canceled.");
	}
	else
	{
		class'CoopRoster'.static.Toast(SoldierText @ "stays with" @ class'CoopRoster'.static.ShortName(CurrentOwner(Unit)) $ ":"
			@ PlayerText @ "is not in the mission.");
	}
}

// Once a second: the requests that cannot go through any more go now, not at the turn's begin.
function Prune()
{
	local XComGameState_Unit Unit;
	local string Why;
	local int i;

	i = 0;
	while (i < PendingUnits.Length)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PendingUnits[i]));
		Why = StaleWhy(Unit, PendingSlots[i]);
		if (Why != "")
		{
			Drop(i, Unit, PendingSlots[i], Why);
			continue;
		}
		i++;
	}
}

defaultproperties
{
	bAlwaysTick=true    // keeps checking while the host's pause menu has the world paused
}
