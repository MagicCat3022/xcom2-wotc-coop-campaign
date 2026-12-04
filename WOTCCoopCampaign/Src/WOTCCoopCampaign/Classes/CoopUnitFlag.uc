//---------------------------------------------------------------------------------------
//  FILE:    CoopUnitFlag.uc
//  PURPOSE: Unit flags (the name and health bar over each unit) show which player a soldier belongs to in a co-op
//           campaign: a tag in that player's color next to the flag, with the player's name ("ANN", at most 8 letters)
//           on a dark backing. The tag is a child of the flag (CoopFlagTag), so it moves with it.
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
const BACK_NAME = 'CoopOwnerTagBack';
const TAG_MAX_CHARS = 8;
const TAG_CHAR_PX = 15;   // UI px per capital of the tag's font (size 22, bold), rounded up
const TAG_PAD = 10;
const TAG_HEIGHT = 34;

static function string OwnerLabel(int Slot)
{
	return (Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST) ? "HOST" : ("P" $ (Slot + 1));
}

// The text of a player's tag: their name in capitals, cut to TAG_MAX_CHARS (the tag grows with it; a long name would
// cover the flag's rank icon).
static function string TagLabel(int Slot)
{
	return Left(Caps(class'CoopRoster'.static.ShortName(Slot)), TAG_MAX_CHARS);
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
		Wanted.AddItem(OwnerToShow(bCoop, Unit.GetTeam(), class'CoopOwnership'.static.OwnerOf(Unit)));
		Shown.AddItem(ShownOwner(Flag, Wanted[Wanted.Length - 1]));
	}
	Changed = Stale(Shown, Wanted);
	for (i = 0; i < Changed.Length; i++)
	{
		Retag(Flags[Changed[i]], Wanted[Changed[i]]);
	}
	return Changed.Length;
}

// The slot the flag's tag shows now; no owner while it has no tag or its tag is hidden. The tag that shows the right
// slot with another name (the player renamed) reads as slot -2, which no flag wants, so TagAll retags it.
static function int ShownOwner(UIUnitFlag Flag, int WantedSlot)
{
	local CoopFlagTag Tag;

	Tag = CoopFlagTag(Flag.GetChildByName(TAG_NAME, false));
	if (Tag == none)
	{
		return class'CoopOwnership'.const.NO_OWNER;
	}
	return (Tag.ShownOwner >= 0 && Tag.ShownOwner == WantedSlot && Tag.ShownName != TagLabel(WantedSlot)) ? -2 : Tag.ShownOwner;
}

static function Retag(UIUnitFlag Flag, int Slot)
{
	local CoopFlagTag Tag;
	local UIBGBox Back;
	local string Label;
	local int Width;

	Tag = CoopFlagTag(Flag.GetChildByName(TAG_NAME, false));
	Back = UIBGBox(Flag.GetChildByName(BACK_NAME, false));
	if (Slot < 0)
	{
		if (Tag != none)
		{
			Tag.ShownOwner = Slot;
			Tag.Hide();
			Back.Hide();
		}
		return;
	}
	if (Tag == none)
	{
		// the backing first: a box made after a text draws over it
		Back = Flag.Spawn(class'UIBGBox', Flag);
		Back.InitBG(BACK_NAME, 0, 0, 10, TAG_HEIGHT, eUIState_Normal);
		Tag = Flag.Spawn(class'CoopFlagTag', Flag);
		Tag.InitText(TAG_NAME);
	}
	Label = TagLabel(Slot);
	Width = Len(Label) * TAG_CHAR_PX + TAG_PAD;
	// left of the rank icon, level with the health bar, its right edge where the old tag's was (checked on screenshots at 960x540)
	Back.SetPosition(-4 - Width - TAG_PAD / 2, -42);
	Back.SetSize(Width + TAG_PAD, TAG_HEIGHT);
	Tag.SetPosition(-4 - Width, -40);
	Tag.SetWidth(Width);
	Tag.ShownOwner = Slot;
	Tag.ShownName = Label;
	Tag.SetHTMLText("<p align='right'><font size='22' color='#" $ OwnerColor(Slot) $ "'><b>" $ class'CoopChat'.static.Escape(Label) $ "</b></font></p>");
	Back.Show();
	Tag.Show();
	`log("flag unit=" $ Flag.StoredObjectID @ "owner=" $ Slot @ "label=" $ Label,, 'CoopFlags');
}
