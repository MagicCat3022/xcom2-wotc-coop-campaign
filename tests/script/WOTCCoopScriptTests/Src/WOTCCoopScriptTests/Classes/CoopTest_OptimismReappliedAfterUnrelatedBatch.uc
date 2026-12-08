// An unrelated host batch lands while the guest's order waits (CoopOptimism). Bob's player equips the magnetic rifle;
// before the host applies the order, the host gives Ann a magnetic rifle of her own, which takes the next ObjectID on the
// host, the ID the guest's own frame gave Bob's new rifle. The guest's own frame goes before the batch lands: the
// fingerprints agree, Ann's rifle is the host's object under that ID, and the guest applies its order again on top: Bob
// holds a magnetic rifle again, under an ObjectID above the merged ones. Nothing is undone and no notice shows.
// Break: the guest leaves its own frame under the merge (the fingerprints differ: a resync request; the ID of Bob's
// rifle is Ann's), or does not apply the order again (Bob holds his old rifle).
class CoopTest_OptimismReappliedAfterUnrelatedBatch extends CoopOptimismFixture;

function Run()
{
	local int AnnNew, BobNew;

	HostSide();
	HostEquip(Ann, Spare.ObjectID);
	AnnNew = PrimaryOf(Ann);
	TakeBatch();

	GuestSide();
	Click(Spare.ObjectID);
	ExpectInt("the ObjectID of Bob's new rifle on the guest (Ann's on the host)", PrimaryOf(Bob), AnnNew);
	Align(Ints(0));
	Merge();
	BobNew = PrimaryOf(Bob);
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectInt("Ann's rifle", PrimaryOf(Ann), AnnNew);
	ExpectStr("Bob's rifle", string(TemplateOf(BobNew)), "AssaultRifle_MG");
	Expect(BobNew > AnnNew, "Bob's rifle applied again took ObjectID" @ BobNew $ ", not above the merged" @ AnnNew);
	ExpectInt("orders applied again", class'CoopOptimism'.default.Reapplied, 1);
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 1);
	ExpectInt("changes undone", class'CoopOptimism'.default.Undone, 0);
	ExpectStr("notices", Toasts(), "");
}
