// When a connection closes during a transfer, the host removes the released pieces of the history in flight from
// the engine's queue, drops the held pieces that end an item already started, and queues again the whole items held
// behind it, ahead of what was queued since the pacer's last tick (CoopHistoryPacer.ConnectionClosed; commits f91d919
// and 7b396e5: lategame_soak and guestquits 2026-11-28).
// Queue: released pieces 1 and 2, then piece 9 queued since. Held: piece 3 ends the released item, pieces 4 and 5
// are a whole item. Worked by hand, the queue becomes 4, 5, 9 and the transfer ends.
// Break: ConnectionClosed keeps the released pieces, drops the whole held items, or queues the end of a released item.
class CoopTest_PacerConnectionClosed extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = `XCOMNETMANAGER;
	NetMgr.OutGameData.Length = 0;
	NetMgr.OutGameData.AddItem(Piece(1, 0, ePDS_Sent));
	NetMgr.OutGameData.AddItem(Piece(2, 608, ePDS_Sent));
	NetMgr.OutGameData.AddItem(Piece(9, 0));
	class'CoopHistoryPacer'.default.Held.Length = 0;
	class'CoopHistoryPacer'.default.Held.AddItem(Piece(3, 1216));
	class'CoopHistoryPacer'.default.Held.AddItem(Piece(4, 0));
	class'CoopHistoryPacer'.default.Held.AddItem(Piece(5, 608));
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.default.MissionAckSlots.Length = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;

	class'CoopHistoryPacer'.static.ConnectionClosed();
	ExpectInts("the engine's queue", OrderIndices(NetMgr.OutGameData), Ints(4, 5, 9));
	ExpectInt("pieces still held", class'CoopHistoryPacer'.default.Held.Length, 0);
	Expect(!class'CoopHistoryPacer'.static.Active(), "the transfer still runs");
}
