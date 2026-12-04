// A guest's loadout screen makes the "Equip Item" frame of UIArmory_Loadout.EquipItem; CoopSquadEdit.ReadEquip reads the
// edit from it (soldier, slot, the HQ inventory item, the item it replaces), and the frame stays out of the history:
// once it is cleaned up, Bob still holds his rookie rifle and the HQ inventory still holds the Chosen rifle. With the
// magnetic rifle (an infinite item: the frame makes a new item of its template) the edit names the inventory's item.
// Break: ReadEquip names the new item instead of the inventory item it came from, or picks the wrong replaced item;
// or the loadout's frame changes the history before it is submitted (UIArmory_Loadout.GetItemFromInventory takes the
// item out of the history's XComHQ).
class CoopTest_SquadEditReadsLoadoutFrame extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local int OldRifle;

	Build();
	OldRifle = PrimaryOf(Bob);
	Frame = LoadoutEquipFrame(Bob, Rifle.ObjectID);
	Expect(class'CoopSquadEdit'.static.ReadEquip(Frame, Edit), "no edit read from the Chosen rifle's frame");
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectInt("the soldier", Edit.Soldier, Bob.ObjectID);
	ExpectInt("the slot", Edit.InvSlot, eInvSlot_PrimaryWeapon);
	ExpectInt("the inventory item", Edit.ItemRef, Rifle.ObjectID);
	ExpectInt("the replaced item", Edit.PrevItem, OldRifle);
	ExpectInt("Bob's primary weapon after the frame", PrimaryOf(Bob), OldRifle);
	Expect(InInventory(Rifle.ObjectID), "the HQ inventory lost the Chosen rifle to a frame that never went in");

	Frame = LoadoutEquipFrame(Bob, Spare.ObjectID);
	Expect(class'CoopSquadEdit'.static.ReadEquip(Frame, Edit), "no edit read from the magnetic rifle's frame");
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectInt("the magnetic rifle's inventory item", Edit.ItemRef, Spare.ObjectID);
	ExpectInt("the item the magnetic rifle replaces", Edit.PrevItem, OldRifle);
}
