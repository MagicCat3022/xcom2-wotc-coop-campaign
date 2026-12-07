// A held history goes to the network manager in batches of 512 pieces, in order, each tagged as released, with a new
// mark per batch (CoopHistoryPacer.Release): 1,100 pieces go as 512, 512 and 76. Queued at once, a history of more
// than about 1,148 pieces never arrives (CoopHistoryPacer's header).
// Break: Release hands over more than BATCH_PIECES pieces, or other pieces than the first ones held.
class CoopTest_PacerBatches extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Sizes, Firsts;
	local int i, Released;

	class'CoopHistoryPacer'.default.Held.Length = 0;
	for (i = 0; i < 1100; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(Piece(i, i * 608));    // the pieces of one item
	}
	class'CoopHistoryPacer'.default.Mark = 7;
	NetMgr = new class'XComGameStateNetworkManager';
	for (i = 0; i < 3; i++)
	{
		class'CoopHistoryPacer'.static.Release(NetMgr);
		Sizes.AddItem(NetMgr.OutGameData.Length);
		Firsts.AddItem(NetMgr.OutGameData[0].OrderIndex);
		Released += NetMgr.OutGameData.Find('PendingState', ePDS_NotHandled) == INDEX_NONE ? 1 : 0;
		NetMgr.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
	}
	ExpectInts("the batch sizes", Sizes, Ints(512, 512, 76));
	ExpectInts("the first piece of each batch", Firsts, Ints(0, 512, 1024));
	ExpectInt("batches with every piece tagged as released", Released, 3);
	ExpectInt("pieces still held", class'CoopHistoryPacer'.default.Held.Length, 0);
	ExpectInt("the mark", class'CoopHistoryPacer'.default.Mark, 10);
}
