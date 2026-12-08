// A guest's turn frames go to the network manager in batches of 48 pieces, so the channel keeps room for the beats
// and commands sent between them (CoopHistoryPacer's header: run 20261208-114822-test_shared_turn-v1tebohf, 394
// pieces at once kept every beat from the host for 11 s): 100 pieces go as 48, 48 and 4, and each mark reports the
// pieces released so far.
// Break: Release hands a transfer of turn frames over in batches of BATCH_PIECES.
class CoopTest_PacerTurnFrameBatches extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local array<int> Sizes;
	local int i;

	class'CoopHistoryPacer'.static.EndTransfer();
	for (i = 0; i < 100; i++)
	{
		class'CoopHistoryPacer'.default.Held.AddItem(Piece(i, i * 608));    // the pieces of one item
	}
	class'CoopHistoryPacer'.default.bFrames = true;
	class'CoopHistoryPacer'.default.Released = 0;
	NetMgr = new class'XComGameStateNetworkManager';
	for (i = 0; i < 3; i++)
	{
		class'CoopHistoryPacer'.static.Release(NetMgr);
		Sizes.AddItem(NetMgr.OutGameData.Length);
		NetMgr.OutGameData.Length = 0;    // TickOutData hands the batch to the channel
	}
	ExpectInts("the batch sizes", Sizes, Ints(48, 48, 4));
	ExpectInt("the pieces released", class'CoopHistoryPacer'.default.Released, 100);
	class'CoopHistoryPacer'.static.EndTransfer();
}
