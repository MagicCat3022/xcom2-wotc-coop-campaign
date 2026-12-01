// A guest claims slot 1 and waits for a roll call, which player 1's game does not answer. Meanwhile the host sends a
// history in batches to every connection, and the claimant, with no slot yet, answers the first batch's mark as player
// 0. The roll call ends: slot 1 is gone, and the claimant gets it in the same frame. The next batch goes out (run
// 20261130-223642-test_guestrestart_silentholder: the transfer waited for player 1's answer until the claimant's
// watchdog reconnected 150 s later).
// Break: CoopRole.RollCallDone leaves the pacer waiting for the answers of the guests that are gone.
class CoopTest_PacerSlotHandedOver extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;

	HostBeforeHellos();
	NetMgr = `XCOMNETMANAGER;
	NetMgr.Connections.Add(1);
	Hello(11, 1);
	Hello(12, 1);
	NetMgr.OutGameData.Length = 0;
	class'CoopHistoryPacer'.default.Held.Length = 0;
	class'CoopHistoryPacer'.default.Held.AddItem(Piece(2, 0));
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.bMarkDue = false;
	class'CoopHistoryPacer'.default.Mark = 1;
	class'CoopHistoryPacer'.default.Awaiting = Ints(1);
	class'CoopHistoryPacer'.static.OnMarkAck(1, 0);

	class'CoopRole'.default.RollReplies.Length = 0;
	class'CoopRole'.static.RollCallDone();
	class'CoopHistoryPacer'.static.Meter();
	ExpectInts("the engine's queue", OrderIndices(NetMgr.OutGameData), Ints(2));
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
