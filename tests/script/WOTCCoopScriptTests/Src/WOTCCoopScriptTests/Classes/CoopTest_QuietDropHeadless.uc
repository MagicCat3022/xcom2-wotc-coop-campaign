// A guest back from a quiet rejoin drops the history pieces at the head of its queue that lack their item's first
// piece: the rest of a history the host kept sending to the other guests, whose start went with the old connection
// (CoopQuietLink.DropHeadless, CoopHistoryPacer.KeepGoing). The engine puts a history together only from the first
// item in InGameData, so the whole history behind them would wait for good. A new item that starts at offset 0 stays,
// also when it has the same HistoryIndex (every whole history has -2).
// Queue 1: pieces 1 and 2 of partial history 7 at offsets 1216 and 1824, then pieces 3 and 4 of a whole history.
// Queue 2: piece 5 of a whole history at offset 1216, then pieces 6 and 7 of the next whole history.
// Worked by hand: queue 1 becomes 3, 4; queue 2 becomes 6, 7; a queue that starts at offset 0 stays as it is.
// Break: DropHeadless removes every piece of the first piece's HistoryIndex, or keeps the headless pieces.
class CoopTest_QuietDropHeadless extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = `XCOMNETMANAGER;
	NetMgr.InGameData.Length = 0;
	NetMgr.InGameData.AddItem(Item(1, 7, 1216, eGDT_HistoryDelta));
	NetMgr.InGameData.AddItem(Item(2, 7, 1824, eGDT_HistoryDelta));
	NetMgr.InGameData.AddItem(Item(3, -2, 0, eGDT_History));
	NetMgr.InGameData.AddItem(Item(4, -2, 608, eGDT_History));
	class'CoopQuietLink'.static.DropHeadless();
	ExpectInts("the queue after the rest of a partial history", OrderIndices(NetMgr.InGameData), Ints(3, 4));

	NetMgr.InGameData.Length = 0;
	NetMgr.InGameData.AddItem(Item(5, -2, 1216, eGDT_History));
	NetMgr.InGameData.AddItem(Item(6, -2, 0, eGDT_History));
	NetMgr.InGameData.AddItem(Item(7, -2, 608, eGDT_History));
	class'CoopQuietLink'.static.DropHeadless();
	ExpectInts("the queue after the rest of a whole history", OrderIndices(NetMgr.InGameData), Ints(6, 7));

	class'CoopQuietLink'.static.DropHeadless();
	ExpectInts("a queue that starts with an item's first piece", OrderIndices(NetMgr.InGameData), Ints(6, 7));
	NetMgr.InGameData.Length = 0;
}

static function XComGameStateNetworkManager.PendingGameData Item(int OrderIndex, int HistoryIndex, int BunchOffset, eGameDataType Kind)
{
	local XComGameStateNetworkManager.PendingGameData Data;

	Data = Piece(OrderIndex, BunchOffset);
	Data.HistoryIndex = HistoryIndex;
	Data.GameDataType = Kind;
	return Data;
}
