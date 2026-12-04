//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSquadSteps.uc
//  PURPOSE: Harness commands of the guest's own Squad Select (spike Q88, tests/test_mission.py
//           test_guest_squadselect): the guest opens it (@guestsquad), clicks the primary weapon of its own soldier
//           there (@gsweapon), and waits until its edit landed or was refused, or on the host until an edit was
//           applied or refused (@waitsquadedit). @squadweapons logs each squad soldier's primary weapon and armor from
//           the history. The wait holds the harness's step list (CoopHarness.WaitKind). Result lines use the
//           'CoopSquad' tag.
//---------------------------------------------------------------------------------------
class CoopGuestSquadSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 60;

var CoopHarness Harness;
var float WaitLeft;
var int StartApplied;     // host: CoopSquadEdit's counts when the wait started
var int StartRefused;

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
		// "@gsweapon TEMPLATE[,TEMPLATE]": in the guest's Squad Select, a click on the primary weapon of the guest's first
		// soldier (in squad order) whose class carries one of the weapons; that soldier's loadout opens on the primary
		// weapon
		ClickWeapon(SplitString(Mid(Cmd, 9), ",", true));
	}
	else if (Left(Cmd, 13) ~= "waitsquadedit")
	{
		// "@waitsquadedit [SECONDS]": a guest's last edit landed or was refused (CoopSquadEdit.SentState); the host
		// applied or refused an edit after this step
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Len(Cmd) > 14 ? float(Mid(Cmd, 14)) : float(DEFAULT_WAIT_SECONDS));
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
	local CoopGuestSquadSelect View;
	local UISquadSelect_ListItem Item;
	local XComGameState_Unit Unit;
	local X2WeaponTemplate Weapon;
	local array<X2WeaponTemplate> Weapons;
	local string TemplateName;
	local int i;

	class'CoopContentTests'.static.CloseRedScreens();
	View = class'CoopSquadEdit'.static.GuestView();
	foreach TemplateNames(TemplateName)
	{
		Weapon = X2WeaponTemplate(class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(TemplateName)));
		if (Weapon != none)
		{
			Weapons.AddItem(Weapon);
		}
	}
	if (View == none || Weapons.Length == 0)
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

// "squad weapons: <unit>/<owner> primary=<template> armor=<template>" for each soldier of the squad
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
				@ "armor=" $ class'CoopSquadEdit'.static.HeldTemplate(Unit.ObjectID, eInvSlot_Armor),, 'CoopSquad');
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
	SetTimer(0.5f, true, nameof(PollWait));
}

function PollWait()
{
	local string Result;

	if (class'CoopRole'.static.IsHost())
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
	WaitLeft -= 0.5f;
	if (Result == "" && WaitLeft > 0)
	{
		return;
	}
	ClearTimer(nameof(PollWait));
	`log("waitsquadedit" @ (Result != "" ? Result : "TIMEOUT"),, 'CoopSquad');
	Harness.WaitKind = '';
	Harness.ScheduleNext();
}
