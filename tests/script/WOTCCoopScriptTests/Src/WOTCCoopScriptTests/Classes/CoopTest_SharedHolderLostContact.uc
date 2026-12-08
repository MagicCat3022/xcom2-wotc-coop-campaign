// The host's turn counter says that the guest who holds the token lost contact as soon as its connection closes, while
// the roll call that follows still runs (CoopSharedTurn.LostContact). The counter kept "Bob acts" for 5.4 s after the
// close, and the host could not act (run 20261207-112724-test_shared_holder_drop-k6t2hkoq, 72.99 s to 78.35 s).
// Break: CounterLine names the holder as acting until the roll call ends.
class CoopTest_SharedHolderLostContact extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopSharedTurn'.default.Holder = 1;
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_HELD;
	ExpectStr("the host's line while Bob acts", class'CoopSharedTurn'.static.CounterLine(0), "Bob is acting");
	class'CoopRole'.static.ConnectionClosed(0, 1);
	ExpectStr("the host's line once Bob's connection closed", class'CoopSharedTurn'.static.CounterLine(0), "Bob lost contact");
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.RollReplies.Length = 0;
	class'CoopRole'.default.RollToken = 0;
	class'CoopSharedTurn'.static.Reset();
	class'CoopDropWait'.static.Reset();
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
