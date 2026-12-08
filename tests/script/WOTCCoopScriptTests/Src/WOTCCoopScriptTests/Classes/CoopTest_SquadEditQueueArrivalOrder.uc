// Two guests take the only Chosen rifle: the host takes the edits off the queue in the order they arrived (CoopSquadEdit.NextFrame),
// Cid's before Bob's, so Cid gets it and only Bob hears of a refusal (one command, naming Bob's slot, with Bob's
// sequence, and Cid's player as the one who took it). Then Bob drops his rookie rifle: the queue keeps its order across
// the kinds.
// Break: the queue applies the edits in another order than they arrived, tells the winner too, or stops at the first
// refusal.
class CoopTest_SquadEditQueueArrivalOrder extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local CoopTestNet Net;
	local int BobRifle, Applied;

	Net = TestNet();
	Build();
	ClearQueue();
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.LastBatchFrame = 0;
	BobRifle = PrimaryOf(Bob);
	Edit = PrimaryEdit(SECOND_GUEST, Cid, Rifle.ObjectID, PrimaryOf(Cid));
	Edit.Seq = 3;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	Edit = PrimaryEdit(1, Bob, Rifle.ObjectID, BobRifle);
	Edit.Seq = 8;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	Edit = DropEdit(1, Bob, BobRifle);
	Edit.Seq = 9;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	while (class'CoopSquadEdit'.default.Queue.Length > 0)
	{
		Frame = class'CoopSquadEdit'.static.NextFrame(Edit);
		if (Frame != none)
		{
			Submit(Frame);
			Applied++;
		}
	}
	ExpectInt("Cid's primary weapon", PrimaryOf(Cid), Rifle.ObjectID);
	Expect(PrimaryOf(Bob) != Rifle.ObjectID, "Bob holds the rifle Cid took first");
	Expect(PrimaryOf(Bob) != BobRifle, "Bob still holds the rookie rifle he dropped");
	ExpectInt("edits applied", Applied, 2);
	ExpectInt("edits refused", class'CoopSquadEdit'.default.RefusedCount, 1);
	ExpectInt("refusals sent", Net.Count("CoopSquadEditRefused"), 1);
	ExpectInts("the refusal: player, sequence, reason, taker, frame", Net.LastInts("CoopSquadEditRefused"),
		Ints(1, 8, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, SECOND_GUEST, 0));
	ExpectInt("the queue", class'CoopSquadEdit'.default.Queue.Length, 0);
	ClearQueue();
}
