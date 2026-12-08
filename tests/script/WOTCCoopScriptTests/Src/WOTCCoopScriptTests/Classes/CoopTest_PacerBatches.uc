// A held history goes to the network manager in batches of 48 pieces, in order, each tagged as released, with a new
// mark per batch (CoopHistoryPacer.Release): 100 pieces go as 48, 48 and 4. A batch of 512 filled the channel, and the
// beats and commands sent after it waited behind it (CoopHistoryPacer's header: 11 s in run
// 20261208-114822-test_shared_turn-v1tebohf, 11 and 13 s in run 20261208-123852-test_shared_link_stream-34dqjvrg).
// Break: Release hands over more than BATCH_PIECES pieces, or other pieces than the first ones held.
class CoopTest_PacerBatches extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Sizes, Firsts;
	local int i, Released;

	class'CoopHistoryPacer'.static.EndTransfer();
	for (i = 0; i < 100; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(Piece(i, i * 608));    // the pieces of one item
	}
	class'CoopHistoryPacer'.default.Mark = 7;
	class'CoopHistoryPacer'.default.Released = 0;
	NetMgr = new class'XComGameStateNetworkManager';
	for (i = 0; i < 3; i++)
	{
		class'CoopHistoryPacer'.static.Release(NetMgr);
		Sizes.AddItem(NetMgr.OutGameData.Length);
		Firsts.AddItem(NetMgr.OutGameData[0].OrderIndex);
		Released += NetMgr.OutGameData.Find('PendingState', ePDS_NotHandled) == INDEX_NONE ? 1 : 0;
		NetMgr.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
	}
	ExpectInts("the batch sizes", Sizes, Ints(48, 48, 4));
	ExpectInts("the first piece of each batch", Firsts, Ints(0, 48, 96));
	ExpectInt("batches with every piece tagged as released", Released, 3);
	ExpectInt("pieces still held", class'CoopHistoryPacer'.default.Held.Length, 0);
	ExpectInt("the pieces released", class'CoopHistoryPacer'.default.Released, 100);
	ExpectInt("the mark", class'CoopHistoryPacer'.default.Mark, 10);
	class'CoopHistoryPacer'.static.EndTransfer();
}
