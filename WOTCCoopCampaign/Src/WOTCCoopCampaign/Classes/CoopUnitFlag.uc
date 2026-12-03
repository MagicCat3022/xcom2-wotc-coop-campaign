//---------------------------------------------------------------------------------------
//  FILE:    CoopUnitFlag.uc
//  PURPOSE: Unit flags (the name and health bar over each unit) show which player a soldier belongs to in a co-op
//           campaign: a short tag in that player's color next to the flag ("HOST", "P2", "P3", "P4"). The tag is a
//           child of the flag (CoopFlagTag), so it moves with it.
//           No class replaces UIUnitFlag, so the mod works beside mods that do (Additional Icons, Unit Flag
//           Extended). UIScreenListener_CoopUnitFlag calls TagAll once a second: every flag of the flag manager, the
//           ones created since the last call too, shows its unit's owner, so a soldier given to another player, a
//           hacked robot (CoopOwnership.InheritOwners) or a unit of a received history shows the new owner within a
//           second. The flag manager's own updates reach no listener.
//           The colors and labels are also the other co-op screens' (the HUD, the chat, the debrief, the squad).
//           A plain Object.
//---------------------------------------------------------------------------------------
class CoopUnitFlag extends Object;

const TAG_NAME = 'CoopOwnerTag';

static function string OwnerLabel(int Slot)
{
	return (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST) ? "HOST" : ("P" $ (Slot + 1));
}

// One color per player slot, readable on the flag's dark background.
static function string OwnerColor(int Slot)
{
	switch (Slot)
	{
		case 0: return "FDCE2B";    // host: gold
		case 1: return "53B45E";    // player 2: green
		case 2: return "E07CE8";    // player 3: pink
		default: return "F29224";   // player 4: orange
	}
}

// The slot whose tag a unit's flag shows: the owner of an XCom unit in a co-op campaign; no owner for everything else.
static function int OwnerToShow(bool bCoop, ETeam Team, int Owner)
{
	return (bCoop && Team == eTeam_XCom) ? Owner : class'CoopOwnership'.const.NO_OWNER;
}

// The flags (by index) whose tag differs from the slot they should show. A flag without a tag shows no owner, so a
// new flag of an owned unit is on the list.
static function array<int> Stale(array<int> Shown, array<int> Wanted)
{
	local array<int> Changed;
	local int i;

	for (i = 0; i < Shown.Length && i < Wanted.Length; i++)
	{
		if (Shown[i] != Wanted[i])
		{
			Changed.AddItem(i);
		}
	}
	return Changed;
}

// Brings every flag of the manager's tags to its unit's owner; the number of flags it changed. Skips a flag whose
// Flash clip has not loaded (a tag cannot be a child of it yet) or whose unit is not in the history.
static function int TagAll(UIUnitFlagManager Manager)
{
	local array<UIUnitFlag> Flags;
	local array<int> Shown, Wanted, Changed;
	local UIUnitFlag Flag;
	local XComGameState_Unit Unit;
	local bool bCoop;
	local int i;

	if (Manager == none)
	{
		return 0;
	}
	bCoop = class'CoopRole'.static.CoopActive();
	foreach Manager.m_arrFlags(Flag)
	{
		if (Flag == none || !Flag.bIsInited)
		{
			continue;
		}
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Flag.StoredObjectID));
		if (Unit == none)
		{
			continue;
		}
		Flags.AddItem(Flag);
		Shown.AddItem(ShownOwner(Flag));
		Wanted.AddItem(OwnerToShow(bCoop, Unit.GetTeam(), class'CoopOwnership'.static.OwnerOf(Unit)));
	}
	Changed = Stale(Shown, Wanted);
	for (i = 0; i < Changed.Length; i++)
	{
		Retag(Flags[Changed[i]], Wanted[Changed[i]]);
	}
	return Changed.Length;
}

// The slot the flag's tag shows now; no owner while it has no tag or its tag is hidden.
static function int ShownOwner(UIUnitFlag Flag)
{
	local CoopFlagTag Tag;

	Tag = CoopFlagTag(Flag.GetChildByName(TAG_NAME, false));
	return Tag != none ? Tag.ShownOwner : class'CoopOwnership'.const.NO_OWNER;
}

static function Retag(UIUnitFlag Flag, int Slot)
{
	local CoopFlagTag Tag;

	Tag = CoopFlagTag(Flag.GetChildByName(TAG_NAME, false));
	if (Slot < 0)
	{
		if (Tag != none)
		{
			Tag.ShownOwner = Slot;
			Tag.Hide();
		}
		return;
	}
	if (Tag == none)
	{
		Tag = Flag.Spawn(class'CoopFlagTag', Flag);
		Tag.InitText(TAG_NAME);
		// left of the rank icon, level with the health bar (checked on screenshots at 960x540)
		Tag.SetPosition(-70, -40);
		Tag.SetWidth(66);
	}
	Tag.ShownOwner = Slot;
	Tag.SetHTMLText("<p align='right'><font size='22' color='#" $ OwnerColor(Slot) $ "'><b>" $ OwnerLabel(Slot) $ "</b></font></p>");
	Tag.Show();
	`log("flag unit=" $ Flag.StoredObjectID @ "owner=" $ Slot @ "label=" $ OwnerLabel(Slot),, 'CoopFlags');
}
