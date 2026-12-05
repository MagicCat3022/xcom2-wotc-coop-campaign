// Two guests take the only Chosen rifle for their soldiers: the host applies the edits in the order they arrive
// (CoopSquadEdit.Process), so Bob's comes first and gets it, and Cid's finds it gone (REFUSE_ITEM_GONE). Cid keeps his
// rookie rifle.
// Break: BuildEquip does not check that the item is still in the HQ inventory (both soldiers hold the one rifle).
class CoopTest_SquadEditTakenItemRefused extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why, CidRifle;

	Build();
	CidRifle = PrimaryOf(Cid);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Rifle.ObjectID, PrimaryOf(Bob)), Why);
	Expect(Frame != none, "Bob's edit is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(SECOND_GUEST, Cid, Rifle.ObjectID, CidRifle), Why);
	Expect(Frame == none, "Cid's edit is applied");
	ExpectInt("why Cid's edit is refused", Why, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE);
	ExpectInt("Bob's primary weapon", PrimaryOf(Bob), Rifle.ObjectID);
	ExpectInt("Cid's primary weapon", PrimaryOf(Cid), CidRifle);
}
