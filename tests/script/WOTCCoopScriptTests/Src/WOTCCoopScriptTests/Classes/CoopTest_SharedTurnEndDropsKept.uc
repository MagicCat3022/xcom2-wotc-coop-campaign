// An order that waits when the shared turn ends (the aliens' turn, a mid-turn initiative of other units) is dropped with
// one notice, and every order shown on the map goes.
// Break: CoopSharedTurn.TakeState drops the order with no notice, or leaves an order's marks on the map.
class CoopTest_SharedTurnEndDropsKept extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	KeepOrder(12);
	class'CoopKeptOrder'.static.Receive(0, "13,3,4,1,15,7,8,2,0,0,0,-");
	Params = TokenStateParams(-1, Nobody, 0, 0, true);
	class'CoopSharedTurn'.static.TakeState(Params);
	Expect(!class'CoopSharedTurn'.default.bPending, "the order is still kept");
	ExpectStr("the notices", Toasts(), "The turn was interrupted. Give the order again.");
	Expect(!class'CoopKeptOrder'.static.Of(0).bOn, "the host's order still shows after the turn ended");
	class'CoopRoster'.default.Toasts.Length = 0;
}
