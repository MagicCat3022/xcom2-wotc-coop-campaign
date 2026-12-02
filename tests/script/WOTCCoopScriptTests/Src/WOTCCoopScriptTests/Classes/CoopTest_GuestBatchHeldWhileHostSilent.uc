// A guest has heard nothing from its host for 23 s, which is past SilenceSeconds - BeatSeconds - 1: the host may count
// it as gone, and it applies a merge before the mod sees it. The guest keeps its batch and sends no merge. Once the
// host's beat is 22 s old the batch goes on (with no connection in a commandlet, it is cleared).
// Break: CoopSession.FlushBatch does not ask CoopHeartbeat.HostLive.
class CoopTest_GuestBatchHeldWhileHostSilent extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(1);
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 23);
	class'CoopSession'.default.BatchObjects = Ints(5);
	class'CoopSession'.static.FlushBatch();
	ExpectInts("objects in the guest's batch while the host may count it as gone", class'CoopSession'.default.BatchObjects, Ints(5));
	Expect(class'CoopSession'.default.bFlushScheduled, "no flush is scheduled to try again");
	ExpectInt("merges sent", Net.MergeSends, 0);

	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 22);
	class'CoopSession'.static.FlushBatch();
	ExpectInt("objects in the guest's batch once the host is heard", class'CoopSession'.default.BatchObjects.Length, 0);
}
