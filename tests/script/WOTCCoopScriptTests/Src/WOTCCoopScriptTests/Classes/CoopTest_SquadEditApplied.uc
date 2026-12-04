// On the host, a guest's squad edit (CoopSquadEdit.BuildEquip) gives its soldier the item: Bob's primary weapon becomes
// the only Chosen rifle in place of his rookie rifle, and the rifle leaves the HQ inventory.
// Break: BuildEquip takes the item from the history's XComHQ instead of its frame's (UIArmory_Loadout.EquipItem does:
// the frame's XComHQ keeps the rifle in its inventory), or it does not add the item to the soldier.
class CoopTest_SquadEditApplied extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why;

	Build();
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Rifle.ObjectID, PrimaryOf(Bob)), Why);
	Expect(Frame != none, "the edit is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	ExpectInt("Bob's primary weapon", PrimaryOf(Bob), Rifle.ObjectID);
	Expect(!InInventory(Rifle.ObjectID), "the HQ inventory still holds the Chosen rifle");
}
