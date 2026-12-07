// A paced send of the shared turn that a closing connection took down goes out again, whole, to the guests still
// connected: they threw its pieces away, so their acknowledgements never come, and the host would wait for them in
// PHASE_SYNC (or stream nothing more) until some other whole send came (CoopHistoryPacer.ConnectionClosed, 3-4 players).
// Break: CoopTacticalNet.TransferDropped ignores a send of the shared turn.
class CoopTest_SharedDroppedSendGoesAgain extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopTacticalNet'.static.TransferDropped();
	Expect(class'CoopTacticalNet'.default.AnnouncedKinds.Find("shared") == INDEX_NONE, "a whole history went out with no send of the shared turn in flight");

	class'CoopSharedTurn'.default.SyncAckSlots = Ints(1, 2);
	class'CoopTacticalNet'.static.TransferDropped();
	Expect(class'CoopTacticalNet'.default.AnnouncedKinds.Find("shared") != INDEX_NONE, "the dropped send of the shared turn did not go out again");
	ExpectInts("the guests the host waits for", class'CoopSharedTurn'.default.SyncAckSlots, Ints(1));
	HeartbeatIdle();
}
