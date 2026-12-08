// Every whole history has HistoryIndex -2, and the receiver's engine puts an item together from every piece of that
// index it holds: a whole history whose pieces arrive before the one ahead of it is applied goes into that one's buffer
// and is lost (run 20261207-070117-test_relay_rejoin: the relay queued behind the join history reached neither guest).
// A batch ends where a second item of an index already in it would start; a batch does not start such an item while
// the batch in flight holds that index; and a whole history of one batch or fewer still goes out as a transfer, so its
// mark holds back what follows.
// Held: the last 6 pieces of a join history of 710, then a relay of 704: the batches are 6, 48 and 48 pieces. Held: a
// whole history of 10 pieces, then one of 5: with the first in flight, the second waits for its answer.
// Break: CoopHistoryPacer.Release batches across the start of an item whose HistoryIndex the batch or the batch in
// flight has (BatchPieces), or Meter hands a whole history of one batch or fewer to the engine with no transfer
// (HoldsWhole).
class CoopTest_PacerWholeHistoriesApart extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Sizes;
	local int i;

	NetMgr = `XCOMNETMANAGER;
	NetMgr.OutGameData.Length = 0;
	class'CoopHistoryPacer'.static.EndTransfer();
	for (i = 704; i < 710; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(WholePiece(i, i));
	}
	for (i = 0; i < 704; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(WholePiece(1000 + i, i));
	}
	for (i = 0; i < 3; i++)
	{
		class'CoopHistoryPacer'.static.Release(NetMgr);
		Sizes.AddItem(NetMgr.OutGameData.Length);
		NetMgr.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
	}
	ExpectInts("the batch sizes", Sizes, Ints(6, 48, 48));

	class'CoopHistoryPacer'.static.EndTransfer();
	Sizes.Length = 0;
	for (i = 0; i < 10; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(WholePiece(i, i));
	}
	for (i = 0; i < 5; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(WholePiece(10 + i, i));
	}
	class'CoopHistoryPacer'.static.Release(NetMgr);
	Sizes.AddItem(NetMgr.OutGameData.Length);
	NetMgr.OutGameData.Length = 0;
	class'CoopHistoryPacer'.default.Awaiting = Ints(1);    // its mark went out, unanswered
	class'CoopHistoryPacer'.static.Release(NetMgr);
	Sizes.AddItem(NetMgr.OutGameData.Length);
	class'CoopHistoryPacer'.default.Awaiting.Length = 0;    // answered
	class'CoopHistoryPacer'.static.Release(NetMgr);
	Sizes.AddItem(NetMgr.OutGameData.Length);
	NetMgr.OutGameData.Length = 0;
	ExpectInts("the batches of two whole histories, the first in flight before the second", Sizes, Ints(10, 0, 5));

	class'CoopHistoryPacer'.static.EndTransfer();
	NetMgr.Connections.Add(1);
	for (i = 0; i < 10; i++)
	{
		NetMgr.OutGameData.AddItem(WholePiece(i, i));
	}
	class'CoopHistoryPacer'.static.Meter();
	Expect(class'CoopHistoryPacer'.static.Active(), "a whole history of 10 pieces went to the engine with no transfer");
	Expect(class'CoopHistoryPacer'.default.bMarkDue, "no mark follows a whole history of 10 pieces");
	class'CoopHistoryPacer'.static.EndTransfer();
	NetMgr.Connections.Remove(NetMgr.Connections.Length - 1, 1);
	NetMgr.OutGameData.Length = 0;
}

// Piece Number of a whole history, queued as the engine's OrderIndex
static function XComGameStateNetworkManager.PendingGameData WholePiece(int OrderIndex, int Number)
{
	local XComGameStateNetworkManager.PendingGameData Data;

	Data = Piece(OrderIndex, Number * 608);
	Data.GameDataType = eGDT_History;
	Data.HistoryIndex = -2;
	return Data;
}
