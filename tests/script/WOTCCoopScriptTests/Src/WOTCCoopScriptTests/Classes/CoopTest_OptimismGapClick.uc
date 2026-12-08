// A click in the gap (design v2, 4.2 step 6; risk O9): the host's "CoopAlign" came and its merge has not. The click's
// frame would sit under the merge, so it stays out of the history; the order goes to the host, and its change shows when
// the batch has landed: Bob holds a magnetic rifle, and the fingerprints agree.
// Break: the gap click's frame goes into the history (the guest's newest frame moves), or the order is not applied after
// the batch (Bob holds his old rifle).
class CoopTest_OptimismGapClick extends CoopOptimismFixture;

function Run()
{
	local int Before;

	HostSide();
	HostEquip(Ann, Spare.ObjectID);
	TakeBatch();

	GuestSide();
	Align(Ints(0));
	Before = `XCOMHISTORY.GetCurrentHistoryIndex();
	Click(Spare.ObjectID);
	ExpectInt("the guest's newest frame after the gap click", `XCOMHISTORY.GetCurrentHistoryIndex(), Before);
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 1);
	Merge();
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectStr("Bob's rifle after the batch", string(TemplateOf(PrimaryOf(Bob))), "AssaultRifle_MG");
	ExpectInt("orders applied", class'CoopOptimism'.default.Reapplied, 1);
}
