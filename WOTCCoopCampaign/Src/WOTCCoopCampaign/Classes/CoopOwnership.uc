//---------------------------------------------------------------------------------------
//  FILE:    CoopOwnership.uc
//  PURPOSE: Which player slot owns a soldier. Stored on the unit as the unit value
//           'CoopOwnerSlot' (cleanup never), so it travels into and out of missions with the
//           unit and is saved with it. No value = nobody owns the soldier yet.
//           Writes must happen on the baton holder (strategy), or in a mission on the machine that runs the rules.
//---------------------------------------------------------------------------------------
class CoopOwnership extends Object;

const OWNER_VALUE = 'CoopOwnerSlot';
const NO_OWNER = -1;

static function int OwnerOf(XComGameState_Unit Unit)
{
	local UnitValue Value;

	if (Unit != none && Unit.GetUnitValue(OWNER_VALUE, Value))
	{
		return int(Value.fValue);
	}
	return NO_OWNER;
}

// Unit must already be in NewGameState (ModifyStateObject); Slot NO_OWNER clears the tag.
static function SetOwner(XComGameState_Unit Unit, int Slot)
{
	if (Slot == NO_OWNER)
	{
		Unit.ClearUnitValue(OWNER_VALUE);
	}
	else
	{
		Unit.SetUnitFloatValue(OWNER_VALUE, float(Slot), eCleanup_Never);
	}
}

// May the player in Slot put this soldier into one of their squad slots?
static function bool CanUse(XComGameState_Unit Unit, int Slot)
{
	local int Owner;

	Owner = OwnerOf(Unit);
	return Owner == NO_OWNER || Owner == Slot;
}

// Ownership policy when a soldier goes on a mission from a squad slot: unowned soldiers
// become the slot owner's; owned soldiers keep their owner. Returns the owner after the call.
static function int ClaimForSquadSlot(XComGameState NewGameState, XComGameState_Unit Unit, int SlotOwner)
{
	if (OwnerOf(Unit) == NO_OWNER)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
		SetOwner(Unit, SlotOwner);
	}
	return OwnerOf(Unit);
}

// The units that a frame of an ability of unit SourceID, already in the history, made XCom units: a unit the ability
// created (the Templar's Ghost) or took control of (a dominated alien, a hacked robot). Each goes to the owner of the
// ability's user, in NewGameState. A non-soldier loses the owner of an earlier control: a robot that Bob hacked goes
// back to the aliens with his slot, and Ann's later hack makes it hers. A soldier keeps its owner: one freed from mind
// control is its player's again. Returns how many.
static function int InheritOwners(XComGameState Frame, int SourceID, XComGameState NewGameState)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit, Before, Source;
	local int SourceOwner, Owner, Count;

	History = `XCOMHISTORY;
	Source = XComGameState_Unit(History.GetGameStateForObjectID(SourceID, , Frame.HistoryIndex));
	SourceOwner = OwnerOf(Source);
	if (SourceOwner == NO_OWNER)
	{
		return 0;
	}
	foreach Frame.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Owner = OwnerOf(Unit);
		if (Unit.ObjectID == Source.ObjectID || Unit.GetTeam() != eTeam_XCom || Owner == SourceOwner
			|| (Owner != NO_OWNER && Unit.IsSoldier()))
		{
			continue;
		}
		Before = XComGameState_Unit(History.GetGameStateForObjectID(Unit.ObjectID, , Frame.HistoryIndex - 1));
		if (Before != none && Before.GetTeam() == eTeam_XCom)
		{
			continue;
		}
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
		SetOwner(Unit, SourceOwner);
		Count++;
		`log("unit" @ Unit.ObjectID @ Unit.GetMyTemplateName() @ "goes to player" @ SourceOwner @ "with an ability of unit" @ SourceID
			$ ((Owner != NO_OWNER) ? " (it had player" @ Owner $ ")" : ""),, 'CoopTactical');
	}
	return Count;
}
