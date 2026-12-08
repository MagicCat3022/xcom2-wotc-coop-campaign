// A real race (CoopOptimism; design v2, 5): the host gives Ann the only Chosen rifle while Bob's player equips it on
// Bob. The host's batch lands first: the guest's order no longer applies on it (the rifle left the HQ for Ann), so the
// change is undone on screen at once with one negative sound, and no notice yet (decision D3). The host's refusal
// follows and brings the one notice, naming the player who took the rifle. The sound does not play again.
// Break: the guest leaves its own frame under the batch (a resync request) or does not apply the order again after it
// (no undo, no sound), the refusal of an order already undone shows no notice, or it plays the sound again.
class CoopTest_OptimismRefusedOnRace extends CoopOptimismFixture;

function Run()
{
	local int Seq;

	HostSide();
	HostEquip(Ann, Rifle.ObjectID);
	TakeBatch();

	GuestSide();
	Seq = Click(Rifle.ObjectID);
	ExpectInt("Bob's rifle after the click", PrimaryOf(Bob), Rifle.ObjectID);
	Align(Ints(0));
	Merge();
	ExpectInt("resync requests", Net.Count("CoopResyncRequest"), 0);
	ExpectInt("Bob's rifle after the host's batch", PrimaryOf(Bob), BobRifle);
	ExpectInt("Ann's rifle", PrimaryOf(Ann), Rifle.ObjectID);
	ExpectInt("negative sounds after the batch", class'CoopOptimism'.default.Undone, 1);
	ExpectStr("notices before the refusal", Toasts(), "");
	Refusal(Seq, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, 0, HostFrame);
	ExpectStr("notices", Toasts(), "Loadout change refused: Ann took that item first.");
	ExpectInt("negative sounds", class'CoopOptimism'.default.Undone, 1);
	ExpectInt("orders pending", class'CoopOptimism'.default.Pending.Length, 0);
	ExpectInt("the newest order", class'CoopSquadEdit'.default.SentState, class'CoopSquadEdit'.const.SENT_REFUSED);
}
