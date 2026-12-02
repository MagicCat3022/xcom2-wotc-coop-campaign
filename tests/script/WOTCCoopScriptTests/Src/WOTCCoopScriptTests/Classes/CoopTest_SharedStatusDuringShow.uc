// While nobody holds the token, a guest's status line says that the last action goes to the players, then that they
// watch it. Only once the host waits for nothing does it say that anyone may act. The cue of an action kept for the
// token names the show while one runs, names the holder while one acts, and is empty while the token is free.
// Break: CoopSharedTurn.TokenLine says "anyone may act." whenever nobody holds the token, or CoopSharedTurn.HeldText
// says the other games show the last action while the token is free.
class CoopTest_SharedStatusDuringShow extends CoopScriptTest;

function Run()
{
	local array<int> Nobody;
	local array<byte> Params;

	SharedTurnGuest(1);
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SYNC);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the sync", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: the last action goes to the players.");
	ExpectText("the cue in the sync", class'CoopSharedTurn'.static.HeldText(), "the other games show the last action");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the show wait", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: the players watch the last action.");
	ExpectText("the cue in the show wait", class'CoopSharedTurn'.static.HeldText(), "the other games show the last action");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_START);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectText("the cue at the turn's start", class'CoopSharedTurn'.static.HeldText(), "the other games show the last action");
	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectText("the cue while the host acts", class'CoopSharedTurn'.static.HeldText(), "is acting");
	Params = TokenStateParams(-1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line with the token free", class'CoopSharedTurn'.static.TokenLine(1), "Shared turn: anyone may act.");
	ExpectStr("the cue with the token free", class'CoopSharedTurn'.static.HeldText(), "");
}
