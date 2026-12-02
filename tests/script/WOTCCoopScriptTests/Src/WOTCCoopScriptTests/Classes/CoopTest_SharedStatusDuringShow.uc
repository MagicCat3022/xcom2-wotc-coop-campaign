// While nobody holds the token, a guest's status line says that the last action goes to the players, then that they
// watch it. Only once the host waits for nothing does it say that anyone may act.
// Break: CoopSharedTurn.TokenLine says "anyone may act." whenever nobody holds the token.
class CoopTest_SharedStatusDuringShow extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SYNC);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the sync", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: the last action goes to the players.");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the show wait", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: the players watch the last action.");
	Params = TokenStateParams(-1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line with the token free", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: anyone may act.");
}
