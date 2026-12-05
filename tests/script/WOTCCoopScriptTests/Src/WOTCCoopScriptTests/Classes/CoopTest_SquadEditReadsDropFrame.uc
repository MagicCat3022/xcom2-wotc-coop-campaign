// A guest's loadout screen makes the "Drop Item From Unit Loadout" frame of UIArmory_LoadoutItem.OnDropItemClicked;
// CoopSquadEdit.ReadDrop reads the edit from it (soldier, the item that left, its slot), and Classify sends it to the host
// as a drop. The frame stays out of the history: Bob still holds his rifle.
// Break: ReadDrop names the item the soldier gets in its place, or no item when PutItemInInventory merged the dropped
// item into a stack; or Classify does not send the frame.
class CoopTest_SquadEditReadsDropFrame extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local array<XComGameState> Frames;
	local XComGameState Frame;
	local int BobRifle;

	Build();
	BobRifle = PrimaryOf(Bob);
	Frame = LoadoutDropFrame(BobRifle);
	Frames.AddItem(Frame);
	ExpectInt("what the ruleset does with the drop frame", class'CoopSquadEdit'.static.Classify(Frames, Edit),
		class'CoopSquadEdit'.const.FRAME_RELAY);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectInt("the kind", Edit.Kind, class'CoopSquadEdit'.const.EDIT_DROP);
	ExpectInt("the soldier", Edit.Soldier, Bob.ObjectID);
	ExpectInt("the dropped item", Edit.ItemRef, BobRifle);
	ExpectInt("the slot", Edit.InvSlot, eInvSlot_PrimaryWeapon);
	ExpectInt("Bob's primary weapon after the frame", PrimaryOf(Bob), BobRifle);
}
