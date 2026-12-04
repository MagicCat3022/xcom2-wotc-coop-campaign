// An edit made against a loadout that changed before its turn is refused (REFUSE_SLOT_CHANGED): Bob's first edit gives
// him the Chosen rifle; his second, sent before the first landed, replaces the rookie rifle he no longer holds with the
// magnetic rifle. Bob keeps the Chosen rifle.
// Break: BuildEquip does not check that the slot still holds the item the edit replaces.
class CoopTest_SquadEditStaleSlotRefused extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why, OldRifle;

	Build();
	OldRifle = PrimaryOf(Bob);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Rifle.ObjectID, OldRifle), Why);
	Expect(Frame != none, "the first edit is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Spare.ObjectID, OldRifle), Why);
	Expect(Frame == none, "the second edit is applied");
	ExpectInt("why the second edit is refused", Why, class'CoopSquadEdit'.const.REFUSE_SLOT_CHANGED);
	ExpectInt("Bob's primary weapon", PrimaryOf(Bob), Rifle.ObjectID);
}
