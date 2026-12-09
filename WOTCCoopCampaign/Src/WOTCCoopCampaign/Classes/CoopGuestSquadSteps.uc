//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSquadSteps.uc
//  PURPOSE: Harness commands of the guest's own Squad Select (tests/test_mission.py test_guest_squadselect and
//           test_guest_squad_race): the guest opens it (@guestsquad), opens the loadout of its own soldier there
//           (@gsloadout, @gsweapon), picks a named item for the selected slot (@gsequip) or drops the soldier's
//           primary weapon (@gsdrop), and waits until its edit landed or was refused, or on the host until an edit
//           was applied or refused (@waitsquadedit), or until it has applied N edits since the game started
//           (@waitsquadapplied). The host holds its queue (@holdsquadedits) and waits for edits in it (@waitsquadqueue).
//           @squadweapons logs each squad soldier's primary weapon, armor and utility items
//           from the history. The waits hold the harness's step list (CoopHarness.WaitKind). Result lines use the
//           'CoopSquad' tag.
//---------------------------------------------------------------------------------------
class CoopGuestSquadSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 60;

var CoopHarness Harness;
var float WaitLeft;
var int StartApplied;     // host: CoopSquadEdit's counts when the wait started
var int StartRefused;
var int QueueWanted;      // host: the wait ends once the queue holds this many edits
var int AppliedWanted;    // host: the wait ends once CoopSquadEdit.Applied reaches this count

static function CoopGuestSquadSteps EnsureSpawned(Actor Spawner)
{
	local CoopGuestSquadSteps Steps;

	foreach Spawner.AllActors(class'CoopGuestSquadSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopGuestSquadSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	if (Cmd ~= "guestsquad")
	{
		// the guest's own Squad Select opens over its screen (CoopGuestSquadSelect.Open)
		class'CoopContentTests'.static.CloseRedScreens();
		`log("guestsquad opened=" $ class'CoopGuestSquadSelect'.static.Open(),, 'CoopSquad');
	}
	else if (Left(Cmd, 9) ~= "gsweapon ")
	{
		// "@gsweapon TEMPLATE[,TEMPLATE]": in the guest's Squad Select (the host's own on the host), a click on the
		// primary weapon of this player's first soldier (in squad order) whose class carries one of the weapons; that
		// soldier's loadout opens on the primary weapon
		ClickWeapon(SplitString(Mid(Cmd, 9), ",", true));
	}
	else if (Cmd ~= "gsloadout")
	{
		// the loadout of this player's first soldier in squad order, on its primary weapon
		ClickWeapon(SplitString("", ",", true));
	}
	else if (Left(Cmd, 8) ~= "gsequip ")
	{
		// "@gsequip TEMPLATE": in the loadout's open list of items, a click on the first item of that template
		`log("gsequip:" @ EquipNamed(name(Mid(Cmd, 8))),, 'CoopSquad');
	}
	else if (Cmd ~= "gsdrop")
	{
		// the Drop Item button of the primary weapon in the loadout on top
		`log("gsdrop:" @ DropPrimary(),, 'CoopSquad');
	}
	else if (Left(Cmd, 15) ~= "holdsquadedits ")
	{
		// "@holdsquadedits 1|0" (host): the queue keeps its edits, or applies them
		class'CoopSquadEdit'.default.bHold = int(Mid(Cmd, 15)) != 0;
		`log("holdsquadedits" @ class'CoopSquadEdit'.default.bHold,, 'CoopSquad');
	}
	else if (Left(Cmd, 15) ~= "applysquadedits")
	{
		// "@applysquadedits [SECONDS]" (host): the held queue applies its edits now, and the step waits until one is
		// applied or refused (as @waitsquadedit)
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartApply(Len(Cmd) > 16 ? float(Mid(Cmd, 16)) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Left(Cmd, 14) ~= "waitsquadqueue")
	{
		// "@waitsquadqueue N [SECONDS]" (host): the queue holds N edits
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartQueueWait(int(Mid(Cmd, 15)));
	}
	else if (Left(Cmd, 16) ~= "waitsquadapplied")
	{
		// "@waitsquadapplied N [SECONDS]" (host): N guest edits were applied or done since the game started. Unlike
		// @waitsquadedit it also ends on an edit applied before the step began.
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartAppliedWait(int(Mid(Cmd, 17)), SecondsAfterCount(Mid(Cmd, 17)));
	}
	else if (Left(Cmd, 13) ~= "waitsquadedit")
	{
		// "@waitsquadedit [SECONDS]": a guest's last edit landed or was refused (CoopSquadEdit.SentState); the host
		// applied or refused an edit after this step
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Len(Cmd) > 14 ? float(Mid(Cmd, 14)) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Left(Cmd, 10) ~= "singleitem")
	{
		// "@singleitem TEMPLATE" (host): the HQ inventory holds exactly one item of that template
		`log("singleitem:" @ SingleItem(name(Mid(Cmd, 11))),, 'CoopSquad');
	}
	else if (Cmd ~= "gsarmory")
	{
		// the Armory main menu of the guest's first soldier in the squad, through the Armory's own opener
		`log("gsarmory:" @ OwnArmory(),, 'CoopSquad');
	}
	else if (Cmd ~= "upgradeready")
	{
		// "@upgradeready" (host): the Modular Weapons are researched, so the Armory menu offers weapon upgrades
		SetModularWeapons();
	}
	else if (Cmd ~= "squadweapons")
	{
		LogWeapons();
	}
	else
	{
		return false;
	}
	return true;
}

static function ClickWeapon(array<string> TemplateNames)
{
	local UISquadSelect View;
	local UISquadSelect_ListItem Item;
	local XComGameState_Unit Unit;
	local X2WeaponTemplate Weapon;
	local array<X2WeaponTemplate> Weapons;
	local string TemplateName;
	local int i;

	class'CoopContentTests'.static.CloseRedScreens();
	View = class'CoopSquadEdit'.static.GuestView();
	if (View == none && class'CoopRole'.static.IsHost())
	{
		View = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	}
	foreach TemplateNames(TemplateName)
	{
		Weapon = X2WeaponTemplate(class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(TemplateName)));
		if (Weapon != none)
		{
			Weapons.AddItem(Weapon);
		}
	}
	if (View == none || (Weapons.Length == 0 && TemplateNames.Length > 0))
	{
		`log("gsweapon failed: view=" $ (View != none) @ "weapons=" $ Weapons.Length,, 'CoopSquad');
		return;
	}
	for (i = 0; i < View.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(View.m_kSlotList.GetItem(i));
		if (Item == none || Item.SlotIndex < 0 || Item.SlotIndex >= View.XComHQ.Squad.Length)
		{
			continue;
		}
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(View.XComHQ.Squad[Item.SlotIndex].ObjectID));
		if (Unit == none || class'CoopOwnership'.static.OwnerOf(Unit) != class'CoopRole'.static.LocalSlot()
			|| Unit.GetSoldierClassTemplate() == none)
		{
			continue;
		}
		if (TemplateNames.Length == 0)
		{
			`log("gsloadout: soldier" @ Unit.ObjectID @ Unit.GetName(eNameType_FullNick) @ "squad slot" @ Item.SlotIndex,, 'CoopSquad');
			Item.OnClickedPrimaryWeapon();
			return;
		}
		foreach Weapons(Weapon)
		{
			if (Unit.GetSoldierClassTemplate().IsWeaponAllowedByClass(Weapon))
			{
				`log("gsweapon: soldier" @ Unit.ObjectID @ Unit.GetName(eNameType_FullNick) @ "class" @ Unit.GetSoldierClassTemplateName()
					@ "squad slot" @ Item.SlotIndex @ "carries" @ Weapon.DataName
					@ "primary=" $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, eInvSlot_PrimaryWeapon),, 'CoopSquad');
				Item.OnClickedPrimaryWeapon();
				return;
			}
		}
	}
	`log("gsweapon failed: no soldier of this player carries one of the weapons",, 'CoopSquad');
}

// The loadout on top lists the items of its open slot: the click on the first one of template TemplateName; "" when it was
// made
static function string EquipNamed(name TemplateName)
{
	local UIArmory_Loadout Loadout;
	local UIArmory_LoadoutItem Item;
	local int i;

	Loadout = UIArmory_Loadout(`SCREENSTACK.GetCurrentScreen());
	if (Loadout == none || Loadout.ActiveList != Loadout.LockerList)
	{
		return "no open item list";
	}
	for (i = 0; i < Loadout.LockerList.ItemCount; i++)
	{
		Item = UIArmory_LoadoutItem(Loadout.LockerList.GetItem(i));
		if (Item != none && Item.ItemTemplate != none && Item.ItemTemplate.DataName == TemplateName && !Item.IsDisabled)
		{
			Loadout.LockerList.SetSelectedIndex(i);
			Loadout.OnItemClicked(Loadout.LockerList, i);
			return "";
		}
	}
	return "no" @ TemplateName @ "in the list";
}

// The Drop Item button of the primary weapon in the loadout on top, as the clear button calls it; "" when it was pressed
static function string DropPrimary()
{
	local UIArmory_Loadout Loadout;
	local UIArmory_LoadoutItem Item;
	local int i;

	Loadout = UIArmory_Loadout(`SCREENSTACK.GetCurrentScreen());
	if (Loadout == none)
	{
		return "no loadout on top";
	}
	if (Loadout.ActiveList == Loadout.LockerList)
	{
		Loadout.OnCancel();
	}
	for (i = 0; i < Loadout.EquippedList.ItemCount; i++)
	{
		Item = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(i));
		if (Item != none && Item.EquipmentSlot == eInvSlot_PrimaryWeapon)
		{
			Item.OnDropItemClicked(none);
			return "";
		}
	}
	return "no primary weapon row";
}

// The HQ inventory keeps one stack of one item of TemplateName, and no other; the items of the template it had, and the
// quantity of each, as a string
static function string SingleItem(name TemplateName)
{
	local XComGameStateHistory History;
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Item;
	local array<StateObjectReference> Kept;
	local StateObjectReference Ref;
	local string Before;
	local int i;

	History = `XCOMHISTORY;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	for (i = XComHQ.Inventory.Length - 1; i >= 0; i--)
	{
		Item = XComGameState_Item(History.GetGameStateForObjectID(XComHQ.Inventory[i].ObjectID));
		if (Item != none && Item.GetMyTemplateName() == TemplateName)
		{
			Before @= Item.ObjectID $ "x" $ Item.Quantity;
			Kept.AddItem(XComHQ.Inventory[i]);
		}
	}
	if (Kept.Length == 0)
	{
		return "none";
	}
	NewState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: test keeps one item");
	XComHQ = XComGameState_HeadquartersXCom(NewState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	for (i = 1; i < Kept.Length; i++)
	{
		XComHQ.Inventory.RemoveItem(Kept[i]);
	}
	Item = XComGameState_Item(NewState.ModifyStateObject(class'XComGameState_Item', Kept[0].ObjectID));
	Item.Quantity = 1;
	`XCOMGAME.GameRuleset.SubmitGameState(NewState);
	return "had" @ Before;
}

// The Armory main menu of the local player's first soldier in the squad; the soldier, or the reason there is none
static function string OwnArmory()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Squad(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) == class'CoopRole'.static.LocalSlot())
		{
			`HQPRES.UIArmory_MainMenu(Ref);
			return "soldier" @ Unit.ObjectID;
		}
	}
	return "no soldier of the local player in the squad";
}

static function SetModularWeapons()
{
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ;

	NewState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: test researches Modular Weapons");
	XComHQ = XComGameState_HeadquartersXCom(NewState.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	XComHQ.bModularWeapons = true;
	`XCOMGAME.GameRuleset.SubmitGameState(NewState);
	`log("upgradeready: modular weapons",, 'CoopSquad');
}

// The upgrades attached to the soldier's primary weapon, joined with ","
static function string Upgrades(XComGameState_Unit Unit)
{
	local XComGameState_Item Weapon;
	local array<name> Names;
	local string Joined;
	local int i;

	Weapon = Unit.GetPrimaryWeapon();
	if (Weapon == none)
	{
		return "";
	}
	Names = Weapon.GetMyWeaponUpgradeTemplateNames();
	for (i = 0; i < Names.Length; i++)
	{
		Joined $= (i > 0 ? "," : "") $ Names[i];
	}
	return Joined;
}

// "squad weapons: <unit>/<owner> primary=<template> armor=<template> utility=<templates> upgrades=<templates>" for each
// soldier of the squad
static function LogWeapons()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Squad(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none)
		{
			`log("squad weapons:" @ Unit.ObjectID $ "/" $ class'CoopOwnership'.static.OwnerOf(Unit)
				@ "primary=" $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, eInvSlot_PrimaryWeapon)
				@ "armor=" $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, eInvSlot_Armor)
				@ "utility=" $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, eInvSlot_Utility)
				@ "upgrades=" $ Upgrades(Unit),, 'CoopSquad');
		}
	}
}

function StartWait(float Seconds)
{
	WaitLeft = Seconds;
	StartApplied = class'CoopSquadEdit'.default.Applied;
	StartRefused = class'CoopSquadEdit'.default.RefusedCount;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = 'SquadEdit';
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// Host: the counts first, then the held queue applies, so the wait sees what it applied
function StartApply(float Seconds)
{
	StartWait(Seconds);
	class'CoopSquadEdit'.default.bHold = false;
	`log("applysquadedits: queue of" @ class'CoopSquadEdit'.default.Queue.Length,, 'CoopSquad');
	class'CoopSquadEdit'.static.Process();
}

function StartQueueWait(int Wanted)
{
	QueueWanted = Wanted;
	WaitLeft = DEFAULT_WAIT_SECONDS * 4;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = 'SquadEdit';
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));
}

function StartAppliedWait(int Wanted, float Seconds)
{
	StartWait(Seconds);
	AppliedWanted = Wanted;
}

// "N SECONDS": the seconds, or the default wait without them
static function float SecondsAfterCount(string Args)
{
	local int Space;

	Space = InStr(Args, " ");
	return Space >= 0 ? float(Mid(Args, Space + 1)) : float(DEFAULT_WAIT_SECONDS);
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local string Result;

	if (QueueWanted > 0)
	{
		Result = class'CoopSquadEdit'.default.Queue.Length >= QueueWanted ? "queued" : "";
	}
	else if (AppliedWanted > 0)
	{
		Result = class'CoopSquadEdit'.default.Applied >= AppliedWanted ? "applied" : "";
	}
	else if (class'CoopRole'.static.IsHost())
	{
		if (class'CoopSquadEdit'.default.Applied > StartApplied)
		{
			Result = "applied";
		}
		else if (class'CoopSquadEdit'.default.RefusedCount > StartRefused)
		{
			Result = "refused";
		}
	}
	else if (class'CoopSquadEdit'.default.SentState == class'CoopSquadEdit'.const.SENT_LANDED)
	{
		Result = "landed";
	}
	else if (class'CoopSquadEdit'.default.SentState == class'CoopSquadEdit'.const.SENT_REFUSED)
	{
		Result = "refused";
	}
	if (Result == "" && WaitLeft > 0)
	{
		return;
	}
	ClearTimer(nameof(PollWait));
	ClearTimer(nameof(CheckWait));
	QueueWanted = 0;
	AppliedWanted = 0;
	`log("waitsquadedit" @ (Result != "" ? Result : "TIMEOUT"),, 'CoopSquad');
	Harness.WaitKind = '';
	Harness.ScheduleNext();
}
