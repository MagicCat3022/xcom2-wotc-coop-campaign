// The rebase cycle of an order the host applied (CoopOptimism; edit authority design v2, 4.2). Bob's player equips the
// magnetic rifle: the change shows at once in the guest's history. The host applies the order, and its batch's
// "CoopAlign" names the order settled. At the "CoopAlign" the guest's own frame goes; the batch lands on the host's
// exact state (the fingerprints agree: no resync request), and the order is done: nothing is applied again and nothing
// undone, Bob holds the host's rifle, and the guest's newest order counts as landed.
// Break: the guest ignores the settle list (the order stays pending), leaves its own frame in the history at the
// "CoopAlign" (Bob holds the guest's rifle while the batch is on its way), or still counts own frames after the batch.
class CoopTest_OptimismSettledByBatch extends CoopOptimismFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local int Why, HostRifle, Seq;

	HostSide();
	Edit = PrimaryEdit(1, Bob, Spare.ObjectID, BobRifle);
	Submit(class'CoopSquadEdit'.static.BuildEdit(Edit, Why));
	HostRifle = PrimaryOf(Bob);
	TakeBatch();

	GuestSide();
	Seq = Click(Spare.ObjectID);
	ExpectInt("the order's sequence", Seq, 1);
	Expect(PrimaryOf(Bob) != BobRifle, "the click's change does not show on the guest");
	Align(Ints(1, Seq));
	ExpectInt("Bob's rifle while the batch is on its way", PrimaryOf(Bob), BobRifle);
	Merge();
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectInt("Bob's rifle", PrimaryOf(Bob), HostRifle);
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 0);
	ExpectInt("orders applied again", class'CoopOptimism'.default.Reapplied, 0);
	ExpectInt("changes undone", class'CoopOptimism'.default.Undone, 0);
	ExpectInt("the newest order", class'CoopSquadEdit'.default.SentState, class'CoopSquadEdit'.const.SENT_LANDED);
	Expect(!class'CoopOptimism'.static.Speculating(), "the guest's history holds own frames after the batch");
}
