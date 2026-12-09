//---------------------------------------------------------------------------------------
//  FILE:    CoopFeedSteps.uc
//  PURPOSE: Harness commands for the Avenger feed (tests/test_avengerfeed.py), each the change a player's click
//           makes: a soldier's new item from the loadout screen (@equip), an item built in Engineering (@builditem),
//           a facility's room opened from the Avenger (@facility). The wait @waitfeed holds the harness's step list
//           (CoopHarness.WaitKind) until the feed lines arrive. Result lines use the 'CoopFeedSteps' tag.
//---------------------------------------------------------------------------------------
class CoopFeedSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 120;

var CoopHarness Harness;
var name Mode;      // the wait under way: 'Feed'
var int WaitCount;  // the count to reach
var float WaitLeft;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "equip" && Parts.Length > 2)
	{
		// "@equip N TEMPLATE": the N-th soldier (GetSoldiers order) gets a new item of TEMPLATE in its slot, the item
		// there before goes back to the HQ's inventory: the "Equip Item" frame of the loadout screen
		Equip(int(Parts[1]), name(Parts[2]));
	}
	else if (Parts[0] ~= "builditem" && Parts.Length > 1)
	{
		// "@builditem TEMPLATE": what Engineering's Build Items screen does for an item with no build time
		// (UIInventory_BuildItems.ManufactureItem), without its research requirements
		BuildItem(name(Parts[1]));
	}
	else if (Parts[0] ~= "facility" && Parts.Length > 1)
	{
		// "@facility TEMPLATE": the facility's room opened, as a click on it in the Avenger opens it
		OpenFacility(name(Parts[1]));
	}
	else if (Parts[0] ~= "waitfeed" && Parts.Length > 1)
	{
		// "@waitfeed N": until N feed lines have arrived since the game started
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('Feed', int(Parts[1]));
	}
	else
	{
		return false;
	}
	return true;
}

static function CoopFeedSteps EnsureSpawned(Actor Spawner)
{
	local CoopFeedSteps Steps;

	foreach Spawner.AllActors(class'CoopFeedSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopFeedSteps');
}

function StartWait(name Kind, int Count)
{
	Mode = Kind;
	WaitCount = Count;
	WaitLeft = float(DEFAULT_WAIT_SECONDS);
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ Count,, 'CoopFeedSteps');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local bool bMet;

	switch (Mode)
	{
	case 'Feed':
		bMet = class'CoopAvengerFeed'.default.Received >= WaitCount;
		break;
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		`log("wait" @ Mode @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

static function Equip(int Index, name TemplateName)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local array<XComGameState_Unit> Soldiers;
	local X2EquipmentTemplate Template;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameState_Item Prev, Item;
	local bool bEquipped;

	XComHQ = `XCOMHQ;
	Soldiers = XComHQ.GetSoldiers();
	Template = X2EquipmentTemplate(class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(TemplateName));
	if (Index >= Soldiers.Length || Template == none)
	{
		`log("equip: no soldier" @ Index @ "or no item template" @ TemplateName,, 'CoopFeedSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Equip Item");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Soldiers[Index].ObjectID));
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	Prev = Unit.GetItemInSlot(Template.InventorySlot, NewGameState);
	if (Prev != none)
	{
		Prev = XComGameState_Item(NewGameState.ModifyStateObject(class'XComGameState_Item', Prev.ObjectID));
		if (Unit.RemoveItemFromInventory(Prev, NewGameState))
		{
			XComHQ.PutItemInInventory(NewGameState, Prev);
		}
	}
	Item = Template.CreateInstanceFromTemplate(NewGameState);
	bEquipped = Unit.AddItemToInventory(Item, Template.InventorySlot, NewGameState);
	if (!bEquipped)
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		`log("equip" @ Index @ TemplateName @ "refused: unit" @ Unit.ObjectID @ "slot" @ Template.InventorySlot,, 'CoopFeedSteps');
		return;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("equip" @ Index @ TemplateName @ "unit" @ Unit.ObjectID @ "item" @ Item.ObjectID @ "replaced" @ (Prev != none ? Prev.ObjectID : 0),, 'CoopFeedSteps');
}

static function BuildItem(name TemplateName)
{
	local X2ItemTemplate Template;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Item;

	Template = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(TemplateName);
	if (Template == none)
	{
		`log("builditem: no item template" @ TemplateName,, 'CoopFeedSteps');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Adding Item Project");
	Item = Template.CreateInstanceFromTemplate(NewGameState);
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', `XCOMHQ.ObjectID));
	XComHQ.PayStrategyCost(NewGameState, Template.Cost, XComHQ.ItemBuildCostScalars);
	Item.OnItemBuilt(NewGameState);
	XComHQ.PutItemInInventory(NewGameState, Item);
	`XEVENTMGR.TriggerEvent('ItemConstructionCompleted', Item, Item, NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("builditem" @ TemplateName @ "item" @ Item.ObjectID,, 'CoopFeedSteps');
}

static function OpenFacility(name TemplateName)
{
	local XComGameState_FacilityXCom Facility;

	Facility = `XCOMHQ.GetFacilityByName(TemplateName);
	if (Facility == none || Facility.GetMyTemplate().SelectFacilityFn == none)
	{
		`log("facility: none to open named" @ TemplateName,, 'CoopFeedSteps');
		return;
	}
	Facility.GetMyTemplate().SelectFacilityFn(Facility.GetReference());
	`log("facility" @ TemplateName @ "opened in room" @ Facility.GetRoom().MapIndex @ "top=" $ `SCREENSTACK.GetCurrentScreen().Class.Name,, 'CoopFeedSteps');
}
