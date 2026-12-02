// A guest's request ends when the host's queue named it and no longer does while another player holds the token: the
// host emptied its queue. A state the host sent before the request reached it does not end the request.
// Break: CoopSharedTurn.TakeState keeps a request that left the queue, or ends one the queue never named.
class CoopTest_SharedQueueLossEndsRequest extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	class'CoopSharedTurn'.static.RequestToken();
	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	Expect(class'CoopSharedTurn'.default.bRequested, "a state sent before the request reached the host ended it");
	Params = TokenStateParams(0, Ints(1));
	class'CoopSharedTurn'.static.TakeState(Params);
	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	Expect(!class'CoopSharedTurn'.default.bRequested, "player 1 still asks for the token after the queue dropped it");
}
