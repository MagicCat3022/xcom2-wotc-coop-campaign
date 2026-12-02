// The host's player gets the token on a request, acts, and asks again: the second request joins the queue.
// Break: CoopSharedTurn.GrantLocal leaves the host's request marked as sent, so RequestToken drops the next one.
class CoopTest_SharedHostAsksAgain extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopSharedTurn'.static.RequestToken();
	ExpectInt("the player who gets the token", class'CoopSharedTurn'.static.PopNext(), 0);
	class'CoopSharedTurn'.static.GrantLocal();
	class'CoopSharedTurn'.static.ReleaseLocal("acted");
	class'CoopSharedTurn'.static.RequestToken();
	ExpectInts("the queue after the host's second request", class'CoopSharedTurn'.default.Queue, Ints(0));
}
