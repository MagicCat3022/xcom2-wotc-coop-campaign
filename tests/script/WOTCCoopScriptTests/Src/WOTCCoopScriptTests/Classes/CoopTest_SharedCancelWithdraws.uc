// A player who cancels its kept order (Escape, a right-click on its soldier) asks for the token no more: the host hears
// "CoopTokenWithdraw". The order's marks go, and no notice shows: the player did it.
// Break: CoopSharedTurn.CancelKept leaves the request in the host's queue (a token comes that nobody wants), leaves the
// marks, or shows a notice.
class CoopTest_SharedCancelWithdraws extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	Net.bClientConnection = true;
	SharedTurnGuest(1);
	KeepOrder(12);
	Expect(class'CoopSharedTurn'.static.CancelKept("Escape"), "the cancel found no kept order");
	Expect(!class'CoopSharedTurn'.default.bPending, "the order is still kept");
	Expect(!class'CoopSharedTurn'.default.bRequested, "player 1 still asks for the token");
	ExpectInts("the withdrawal sent", Net.LastInts("CoopTokenWithdraw"), Ints(1));
	Expect(!class'CoopKeptOrder'.static.Of(1).bOn, "the cancelled order still shows");
	ExpectStr("the notices", Toasts(), "");
	Expect(!class'CoopSharedTurn'.static.CancelKept("Escape"), "a second Escape found an order to cancel");
}
