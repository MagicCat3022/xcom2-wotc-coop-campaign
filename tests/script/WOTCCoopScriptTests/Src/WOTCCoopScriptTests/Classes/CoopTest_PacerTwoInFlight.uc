// While marks come back fast, a second batch goes out before the answer to the first, and a third waits for an answer
// (CoopHistoryPacer.SecondInFlight): 200 pieces, no answer for three ticks, the last round trip at most twice the
// fastest plus 0.1 s. With a slower last round trip one batch at a time goes out. An answer to the newest mark lets
// the next batch go.
// Break: Meter waits for every answer before the next batch, releases a batch while two are unanswered, or
// SecondInFlight ignores the round trip.
class CoopTest_PacerTwoInFlight extends CoopScriptTest;

function Run()
{
	ExpectInts("pieces out in four ticks, fast marks, mark 2 answered before the fourth", Flight(0.1, 0.25, 2), Ints(48, 48, 0, 48));
	ExpectInts("pieces out in four ticks, slow marks, mark 1 answered before the fourth", Flight(0.1, 0.35, 1), Ints(48, 0, 0, 48));
}

// The pieces each of four ticks hands to the engine: the transfer's fastest and last round trips as given, and the
// answer to its mark Answer before the fourth tick
function array<int> Flight(float Fastest, float Last, int Answer)
{
	local CoopTestNet Net;
	local array<int> Sizes, Peers;
	local int FirstMark, i;

	Net = TestNet();
	Net.Connections.Add(1);
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopHistoryPacer'.static.EndTransfer();
	for (i = 0; i < 200; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(Piece(i, i * 608));    // the pieces of one item
	}
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.FastestTrip = Fastest;
	class'CoopHistoryPacer'.default.LastTrip = Last;
	FirstMark = class'CoopHistoryPacer'.default.Mark;
	Peers = class'CoopHistoryPacer'.static.Peers();
	for (i = 0; i < 4; i++)
	{
		if (i == 3)
		{
			class'CoopHistoryPacer'.static.OnMarkAck(FirstMark + Answer, Peers[0] < 0 ? 1 : Peers[0]);
		}
		class'CoopHistoryPacer'.static.Meter();
		Sizes.AddItem(Net.OutGameData.Length);
		Net.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
	}
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopHistoryPacer'.default.FastestTrip = 0;    // the link's trip outlives a transfer
	Net.Connections.Length = 0;
	return Sizes;
}
