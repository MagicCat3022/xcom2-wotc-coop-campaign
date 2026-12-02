// A guest's game froze for 30 s with a batch collected. Its first send after the block finds the host's beat fresh (the
// block reset the silence), but the host heard nothing from this game for 30 s: the guest leaves the connection
// (CoopHeartbeat.CheckOwnBlock) and keeps the batch.
// Break: CoopHeartbeat.HostLive does not judge this game's own block.
class CoopTest_WokenGuestHoldsBatch extends CoopScriptTest;

function Run()
{
	TestNet();
	BatonPlayers(1);
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeOwnGame(30);
	class'CoopSession'.default.BatchObjects = Ints(5);
	class'CoopSession'.static.FlushBatch();
	Expect(class'CoopLink'.default.bTearDownPending, "the woken guest did not leave the connection");
	ExpectInts("objects in the woken guest's batch", class'CoopSession'.default.BatchObjects, Ints(5));
}
