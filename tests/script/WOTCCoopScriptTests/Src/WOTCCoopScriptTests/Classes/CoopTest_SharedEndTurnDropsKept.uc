// A player who presses End Turn while an order waits drops the order: its marks go, and one notice says why.
// Break: CoopSharedTurn.PressReady drops the order with no notice, with another notice, or keeps its marks.
class CoopTest_SharedEndTurnDropsKept extends CoopScriptTest;

function Run()
{
	SharedTurnGuest(1);
	KeepOrder(12);
	class'CoopSharedTurn'.static.PressReady();
	Expect(!class'CoopSharedTurn'.default.bPending, "the order is still kept");
	Expect(!class'CoopKeptOrder'.static.Of(1).bOn, "the dropped order still shows");
	ExpectStr("the notices", Toasts(), "Order cancelled: you pressed End Turn.");
	class'CoopRoster'.default.Toasts.Length = 0;
}
