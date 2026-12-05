// A drop the history no longer allows is refused with its reason: the sender's soldier is another player's
// (REFUSE_NOT_OWNER), the item is gone from the history (REFUSE_ITEM_GONE), the item is in the HQ inventory already, so
// no soldier holds it (REFUSE_SLOT_CHANGED), and the item is in another slot than the edit says (REFUSE_SLOT_CHANGED).
// Nothing changes.
// Break: BuildDrop skips one of the checks (the owner of the sender's soldier, an item gone, an item in the HQ
// inventory, the slot).
class CoopTest_SquadEditDropRefusals extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local int Why, BobRifle;

	Build();
	BobRifle = PrimaryOf(Bob);
	Frame = class'CoopSquadEdit'.static.BuildDrop(DropEdit(2, Bob, BobRifle), Why);
	Expect(Frame == none, "the drop for another player's soldier is applied");
	ExpectInt("not the sender's soldier", Why, class'CoopSquadEdit'.const.REFUSE_NOT_OWNER);
	Edit = DropEdit(1, Bob, BobRifle);
	Edit.ItemRef = 99999;
	Frame = class'CoopSquadEdit'.static.BuildDrop(Edit, Why);
	Expect(Frame == none, "the drop of an item that is gone is applied");
	ExpectInt("item gone", Why, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE);
	Frame = class'CoopSquadEdit'.static.BuildDrop(DropEdit(1, Bob, Rifle.ObjectID), Why);
	Expect(Frame == none, "the drop of an item nobody holds is applied");
	ExpectInt("item in the HQ inventory", Why, class'CoopSquadEdit'.const.REFUSE_SLOT_CHANGED);
	Edit = DropEdit(1, Bob, BobRifle);
	Edit.InvSlot = eInvSlot_Utility;
	Frame = class'CoopSquadEdit'.static.BuildDrop(Edit, Why);
	Expect(Frame == none, "the drop with another slot is applied");
	ExpectInt("another slot", Why, class'CoopSquadEdit'.const.REFUSE_SLOT_CHANGED);
	ExpectInt("Bob's primary weapon", PrimaryOf(Bob), BobRifle);
}
