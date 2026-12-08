// The host's answer to an order whose goal holds already (design v2, 2.2 step 3): Bob's player sends the same equip
// twice (the Chosen rifle into Bob's primary slot). The first applies; the second finds Bob holding that rifle and ends
// with no change: "CoopSquadEditDone" (player, sequence, frame) goes out, no refusal, no frame.
// Break: the host builds the second order anyway and refuses it (the rifle left the HQ) instead of answering "no change".
class CoopTest_SquadEditSameIntentNoChange extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local CoopTestNet Net;
	local int BobRifle;

	Net = TestNet();
	Build();
	ClearQueue();
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.LastBatchFrame = 5;
	BobRifle = PrimaryOf(Bob);
	Edit = PrimaryEdit(1, Bob, Rifle.ObjectID, BobRifle);
	Edit.Seq = 3;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	Edit.Seq = 4;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	Frame = class'CoopSquadEdit'.static.NextFrame(Edit);
	Expect(Frame != none, "the first order is refused");
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Frame = class'CoopSquadEdit'.static.NextFrame(Edit);
	Expect(Frame == none, "the second order has a frame");
	ExpectInt("refusals sent", Net.Count("CoopSquadEditRefused"), 0);
	ExpectInts("the no change answer: player, sequence, frame", Net.LastInts("CoopSquadEditDone"), Ints(1, 4, 5));
	ExpectInt("Bob's rifle", PrimaryOf(Bob), Rifle.ObjectID);
	ClearQueue();
}
