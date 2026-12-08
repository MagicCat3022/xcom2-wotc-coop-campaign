// The host shows the order of a guest whose connection is live, and ignores one that comes in the name of a guest whose
// connection is not (a late command of a player who left would draw marks nobody ends).
// Break: CoopKeptOrder.Receive drops a live guest's order, or takes the order of a slot that is not live.
class CoopTest_KeptOrderFromLiveGuest extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopKeptOrder'.static.Receive(1, "12,3,4,1,15,7,8,2,0,0,0,-");
	Expect(class'CoopKeptOrder'.static.Of(1).bOn, "player 1's order does not show on the host");
	ExpectInt("player 1's soldier", class'CoopKeptOrder'.static.Of(1).Unit, 12);
	class'CoopKeptOrder'.static.Receive(2, "13,3,4,1,15,7,8,2,0,0,0,-");
	Expect(!class'CoopKeptOrder'.static.Of(2).bOn, "the order of player 2, who is not connected, shows on the host");
	class'CoopKeptOrder'.static.ForgetAll("test over");
}
