// The fastest round trip of a mark is the link's, kept from one transfer to the next until a connection closes
// (CoopHistoryPacer.SecondInFlight). A transfer whose marks take 0.1 s, then one whose first mark takes 2 s: the second
// transfer sends one batch at a time. After a close the link's trip is learned again, so the same 2 s transfer sends
// two. Measured per transfer, every trip of a slow link was about 2 s and 6 of 9 batches went out two at a time (run
// 20261208-131642-test_shared_turn-chjqhbwf).
// Break: Meter forgets the fastest trip when a transfer starts, or ConnectionClosed keeps it while no transfer runs.
class CoopTest_PacerLinkTripKept extends CoopScriptTest;

function Run()
{
	ExpectInts("pieces out in the slow transfer's ticks after the answer to its newest mark", SlowTransfer(false), Ints(48, 0));
	ExpectInts("pieces out in the same ticks after a close", SlowTransfer(true), Ints(48, 48));
}

// A transfer of 60 pieces whose marks take 0.1 s, a connection close if bClose, then a transfer of 200 pieces whose
// first marks take 2 s: the pieces of the two ticks after the answer to its newest mark
function array<int> SlowTransfer(bool bClose)
{
	local WorldInfo WI;
	local CoopTestNet Net;
	local array<int> Sizes;
	local float Started;
	local int Slot, i;

	WI = class'WorldInfo'.static.GetWorldInfo();
	Started = WI.RealTimeSeconds;
	Net = TestNet();
	Net.Connections.Add(1);
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopHistoryPacer'.default.FastestTrip = 0;
	class'CoopHistoryPacer'.default.LastTrip = 0;
	Slot = class'CoopHistoryPacer'.static.Peers()[0];
	Slot = Slot < 0 ? 1 : Slot;

	Queue(Net, 60);
	WI.RealTimeSeconds = 100;
	class'CoopHistoryPacer'.static.Meter(true);    // starts the transfer and releases 48
	for (i = 0; i < 2; i++)
	{
		Net.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
		class'CoopHistoryPacer'.static.Meter();    // its mark
		WI.RealTimeSeconds += 0.1;
		class'CoopHistoryPacer'.static.OnMarkAck(class'CoopHistoryPacer'.default.Mark, Slot);
		class'CoopHistoryPacer'.static.Meter();    // the next batch, or the transfer's end
	}
	Expect(!class'CoopHistoryPacer'.static.Active(), "the fast transfer still runs");
	if (bClose)
	{
		class'CoopHistoryPacer'.static.ConnectionClosed();
	}

	Queue(Net, 200);
	WI.RealTimeSeconds = 200;
	class'CoopHistoryPacer'.static.Meter(true);
	for (i = 0; i < 2; i++)
	{
		Net.OutGameData.Length = 0;
		class'CoopHistoryPacer'.static.Meter();    // a mark, and a second batch while the last trip was fast
	}
	Net.OutGameData.Length = 0;
	WI.RealTimeSeconds = 202;    // the answer to the newest mark
	class'CoopHistoryPacer'.static.OnMarkAck(class'CoopHistoryPacer'.default.Mark, Slot);
	for (i = 0; i < 2; i++)
	{
		class'CoopHistoryPacer'.static.Meter();
		Sizes.AddItem(Net.OutGameData.Length);
		Net.OutGameData.Length = 0;
	}
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopHistoryPacer'.default.FastestTrip = 0;
	Net.Connections.Length = 0;
	WI.RealTimeSeconds = Started;
	return Sizes;
}

// Count pieces of one item queued in the engine's queue
static function Queue(CoopTestNet Net, int Count)
{
	local int i;

	for (i = 0; i < Count; i++)
	{
		Net.OutGameData.AddItem(Piece(i, i * 608));
	}
}
