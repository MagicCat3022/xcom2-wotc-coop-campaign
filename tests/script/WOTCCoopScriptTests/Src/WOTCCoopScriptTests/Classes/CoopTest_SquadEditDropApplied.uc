// On the host, a guest's drop (CoopSquadEdit.BuildDrop) takes the item off its soldier and puts it back into the HQ
// inventory, and the slot gets the best infinite item: Bob takes the Chosen rifle, then drops it; the rifle is in the
// inventory again, and Bob holds another weapon, not none.
// Break: BuildDrop leaves the item on the soldier, does not put it into the HQ inventory, or leaves the slot empty.
class CoopTest_SquadEditDropApplied extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why;

	Build();
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Rifle.ObjectID, PrimaryOf(Bob)), Why);
	Expect(Frame != none, "the equip is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	ExpectInt("Bob's primary weapon", PrimaryOf(Bob), Rifle.ObjectID);
	Frame = class'CoopSquadEdit'.static.BuildDrop(DropEdit(1, Bob, Rifle.ObjectID), Why);
	Expect(Frame != none, "the drop is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Expect(InInventory(Rifle.ObjectID), "the HQ inventory does not hold the dropped rifle");
	Expect(PrimaryOf(Bob) != Rifle.ObjectID, "Bob still holds the dropped rifle");
	Expect(PrimaryOf(Bob) != 0, "Bob's primary weapon slot is empty: it takes the best infinite item");
}
