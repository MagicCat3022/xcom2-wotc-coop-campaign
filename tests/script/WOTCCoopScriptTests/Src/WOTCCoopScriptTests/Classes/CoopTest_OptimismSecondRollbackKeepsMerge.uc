// Two host batches while the guest's order waits (design v2, 7; the probe CoopTest_ProbeSecondRollbackKeepsMerge on the
// real code). Each batch lands in its padded frame, and the order is applied again above it. The second rollback takes
// only the frame applied again: the first batch's change (Ann's magnetic rifle) stays, the second (Cid's) lands, and
// Bob holds the Chosen rifle again on top; the fingerprints agree after each batch.
// Break: the guest's own frames still start where the click's frame was after a rollback (the second rollback takes the
// first batch's frame too: the fingerprints differ, a resync request), or no order is applied again after a batch
// (nothing of the guest's is left for the second rollback).
class CoopTest_OptimismSecondRollbackKeepsMerge extends CoopOptimismFixture;

function Run()
{
	local array<byte> FirstBatch;
	local string FirstFp;
	local int FirstFrame, AnnNew;

	HostSide();
	HostEquip(Ann, Spare.ObjectID);
	AnnNew = PrimaryOf(Ann);
	TakeBatch();
	FirstBatch = HostBatch;
	FirstFp = HostFp;
	FirstFrame = HostFrame;
	HostEquip(Cid, Spare.ObjectID);
	TakeBatch();

	GuestSide();
	Click(Rifle.ObjectID);
	Swap(FirstBatch, FirstFp, FirstFrame);
	Align(Ints(0));
	Merge();
	Swap(FirstBatch, FirstFp, FirstFrame);
	Align(Ints(0));
	Merge();
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectInt("rollbacks", class'CoopOptimism'.default.Rollbacks, 2);
	ExpectInt("Ann's rifle (the first batch)", PrimaryOf(Ann), AnnNew);
	ExpectStr("Cid's rifle (the second batch)", string(TemplateOf(PrimaryOf(Cid))), "AssaultRifle_MG");
	ExpectInt("Bob's rifle", PrimaryOf(Bob), Rifle.ObjectID);
}

// The batch the guest gets next and the one after it change places
function Swap(out array<byte> OtherBatch, out string OtherFp, out int OtherFrame)
{
	local array<byte> Bytes;
	local string Fp;
	local int Frame;

	Bytes = HostBatch;
	Fp = HostFp;
	Frame = HostFrame;
	HostBatch = OtherBatch;
	HostFp = OtherFp;
	HostFrame = OtherFrame;
	OtherBatch = Bytes;
	OtherFp = Fp;
	OtherFrame = Frame;
}
