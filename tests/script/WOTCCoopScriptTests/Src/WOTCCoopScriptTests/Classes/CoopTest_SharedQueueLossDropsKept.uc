// An order whose request left the host's queue (the host emptied it) is dropped with one notice.
// Break: CoopSharedTurn.TakeState ends the request and drops the order with no notice.
class CoopTest_SharedQueueLossDropsKept extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	KeepOrder(12);
	Params = TokenStateParams(0, Ints(1));
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the notices while queued", Toasts(), "");
	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	Expect(!class'CoopSharedTurn'.default.bPending, "the order is still kept");
	ExpectStr("the notices", Toasts(), "The turn was interrupted. Give the order again.");
	class'CoopRoster'.default.Toasts.Length = 0;
}
