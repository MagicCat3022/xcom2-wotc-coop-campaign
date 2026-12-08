// The same intent on the guest (design v2, 5 point 6): the host put the magnetic rifle on Bob itself while Bob's player
// equipped it. The host answers "no change" at its batch frame; the guest keeps the change until the batch lands, then
// drops the order: no undo, no sound, no notice, nothing applied again, and Bob holds the host's rifle.
// Break: the guest forgets the "no change" answer until the batch lands (the order is applied again on the host's
// batch, no longer applies there and is undone with a sound).
class CoopTest_OptimismDoneSilent extends CoopOptimismFixture;

function Run()
{
	local int Seq, HostRifle;

	HostSide();
	HostEquip(Bob, Spare.ObjectID);
	HostRifle = PrimaryOf(Bob);
	TakeBatch();

	GuestSide();
	Seq = Click(Spare.ObjectID);
	Listener.OnRemoteCommand("CoopSquadEditDone", IntParams(Ints(1, Seq, HostFrame)));
	Expect(PrimaryOf(Bob) != BobRifle, "the change is undone before the host's batch lands");
	Align(Ints(0));
	Merge();
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectInt("Bob's rifle", PrimaryOf(Bob), HostRifle);
	ExpectInt("negative sounds", class'CoopOptimism'.default.Undone, 0);
	ExpectStr("notices", Toasts(), "");
	ExpectInt("orders applied again", class'CoopOptimism'.default.Reapplied, 0);
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 0);
	ExpectInt("the newest order", class'CoopSquadEdit'.default.SentState, class'CoopSquadEdit'.const.SENT_LANDED);
}
