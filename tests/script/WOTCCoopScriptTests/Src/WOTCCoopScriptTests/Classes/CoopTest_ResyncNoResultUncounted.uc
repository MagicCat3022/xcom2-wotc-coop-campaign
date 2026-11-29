// A resync that ends without any guest's result (every guest it went to left during the transfer) does not count
// towards CoopResync.MaxAttempts (CoopResync.Tick), so two interrupted resyncs leave the host able to start the next.
// While a guest it went to is still connected, the resync counts.
// Break: Tick keeps the count of a resync that ended without a result.
class CoopTest_ResyncNoResultUncounted extends CoopScriptTest;

function Run()
{
	class'CoopResync'.default.bStarting = false;
	class'CoopResync'.default.Attempts = 2;
	class'CoopResync'.default.DoneSlots = Ints(1);
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopResync'.static.Tick();
	ExpectInt("attempts while the guest is still loading", class'CoopResync'.default.Attempts, 2);

	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopResync'.static.Tick();
	ExpectInt("attempts after the only guest left without a result", class'CoopResync'.default.Attempts, 1);
	ExpectInt("guests the host still waits on", class'CoopResync'.default.DoneSlots.Length, 0);
}
