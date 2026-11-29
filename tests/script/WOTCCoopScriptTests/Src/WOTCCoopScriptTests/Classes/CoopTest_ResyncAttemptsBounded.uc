// A guest whose resyncs leave it out of sync asks the host again, at most twice in a row (CoopResync.MaxAttempts):
// the third mismatch gives up and sends no request (CoopResync.Ask). A merge that finds the copies in sync
// (CoopResync.InSync) lets it ask again. Each Avenger load ends the request under way (GuestLoaded clears bAsked).
// Break: Ask without the attempt limit, or InSync that keeps the count.
class CoopTest_ResyncAttemptsBounded extends CoopScriptTest;

function Run()
{
	class'CoopResync'.default.Attempts = 0;
	class'CoopResync'.default.bGaveUp = false;
	class'CoopResync'.default.bAsked = false;
	class'CoopResync'.default.bLoading = false;

	class'CoopResync'.static.Ask("first mismatch");
	Expect(class'CoopResync'.default.bAsked, "the first mismatch sent no request");
	class'CoopResync'.default.bAsked = false;
	class'CoopResync'.static.Ask("still out of sync after the first resync");
	Expect(class'CoopResync'.default.bAsked, "the mismatch after the first resync sent no request");
	class'CoopResync'.default.bAsked = false;
	class'CoopResync'.static.Ask("still out of sync after the second resync");
	Expect(!class'CoopResync'.default.bAsked, "the mismatch after two resyncs in a row sent a third request");
	Expect(class'CoopResync'.default.bGaveUp, "the mismatch after two resyncs in a row did not give up");

	class'CoopResync'.static.InSync();
	class'CoopResync'.static.Ask("a mismatch after the copies were in sync again");
	Expect(class'CoopResync'.default.bAsked, "a mismatch after an in-sync merge sent no request");
}
