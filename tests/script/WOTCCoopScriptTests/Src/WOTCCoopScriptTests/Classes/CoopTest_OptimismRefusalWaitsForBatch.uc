// A refusal that comes before the host's batch it names (CoopOptimism; design v2, 4.2 step 5). Bob's player equips the
// Chosen rifle, and the host refuses the order (the lab's @refuseedit: the rifle is still in the HQ) at a batch frame the
// guest has not merged yet. The change stays until that batch lands; then the order is undone, not applied again: Bob
// holds his old rifle, with one negative sound and one notice.
// Break: the batch applies the refused order again (Bob keeps the Chosen rifle), or the undo comes before the guest has
// the batch the refusal names.
class CoopTest_OptimismRefusalWaitsForBatch extends CoopOptimismFixture;

function Run()
{
	local int Seq;

	HostSide();
	HostEquip(Ann, Spare.ObjectID);
	TakeBatch();

	GuestSide();
	Seq = Click(Rifle.ObjectID);
	Refusal(Seq, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, -1, HostFrame);
	ExpectInt("Bob's rifle before the batch the refusal names", PrimaryOf(Bob), Rifle.ObjectID);
	ExpectStr("notices before the batch", Toasts(), "");
	Align(Ints(0));
	Merge();
	ExpectInt("Bob's rifle after the batch", PrimaryOf(Bob), BobRifle);
	ExpectInt("orders applied again", class'CoopOptimism'.default.Reapplied, 0);
	ExpectInt("negative sounds", class'CoopOptimism'.default.Undone, 1);
	ExpectStr("notices", Toasts(), "Loadout change refused: Another player took that item first.");
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 0);
}
