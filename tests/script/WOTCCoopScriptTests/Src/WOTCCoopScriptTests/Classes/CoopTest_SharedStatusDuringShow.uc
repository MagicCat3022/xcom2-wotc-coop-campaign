// While nobody holds the token, a guest's status line says that the last action goes to the players, then that they
// watch it. Only once the host waits for nothing does it say that anyone may act, and it adds how to finish: End Turn.
// A player with an action in line hears who it waits for and whether it goes next. The line carries no "Shared turn:"
// label (the banner says it) and no word "token".
// Break: CoopSharedTurn.TokenLine says "Anyone may act." whenever nobody holds the token, drops the End Turn hint, puts
// "Shared turn:" back in front, says "token", or tells a waiting player only who acts.
class CoopTest_SharedStatusDuringShow extends CoopScriptTest;

function Run()
{
	local array<int> Nobody, Line;
	local array<byte> Params;

	SharedTurnGuest(1);
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SYNC);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the sync", class'CoopSharedTurn'.static.TokenLine(1), "The last action goes to the players.");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_SHOWN);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line in the show wait", class'CoopSharedTurn'.static.TokenLine(1), "The players watch the last action.");
	Params = TokenStateParams(-1, Nobody, class'CoopSharedTurn'.const.PHASE_START);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line at the turn's start", class'CoopSharedTurn'.static.TokenLine(1), "The new turn goes to the players.");
	Params = TokenStateParams(-1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line with the token free", class'CoopSharedTurn'.static.TokenLine(1), "Anyone may act. End Turn when you are done.");
	class'CoopSharedTurn'.default.ReadySlots.AddItem(1);
	ExpectStr("the status line of a player who pressed End Turn", class'CoopSharedTurn'.static.TokenLine(1), "Anyone may act. Ready: you.");
	class'CoopSharedTurn'.default.ReadySlots.Length = 0;

	Params = TokenStateParams(1, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectStr("the status line of the holder", class'CoopSharedTurn'.static.TokenLine(1), "You act. End Turn when you are done.");

	Params = TokenStateParams(0, Nobody);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectText("the status line while the host acts", class'CoopSharedTurn'.static.TokenLine(1), " acts.");
	Expect(InStr(class'CoopSharedTurn'.static.TokenLine(1), "Waiting") == INDEX_NONE, "a player with nothing in line is told to wait");
	class'CoopSharedTurn'.default.bPending = true;
	ExpectText("the status line of a player with a kept action", class'CoopSharedTurn'.static.TokenLine(1), "Waiting for ");
	ExpectText("the status line of a player with a kept action", class'CoopSharedTurn'.static.TokenLine(1), " to finish. Your action goes next.");
	Line.AddItem(2);
	Line.AddItem(1);
	Params = TokenStateParams(0, Line);
	class'CoopSharedTurn'.static.TakeState(Params);
	ExpectText("the status line of the second player in line", class'CoopSharedTurn'.static.TokenLine(1), "Your action goes after the other waiting players.");
	ExpectText("the status line of the first player in line", class'CoopSharedTurn'.static.TokenLine(2), "Your action goes next.");
	Expect(InStr(class'CoopSharedTurn'.static.TokenLine(1), "oken") == INDEX_NONE, "the status line says token");
	Expect(InStr(class'CoopSharedTurn'.static.TokenLine(1), "Shared turn") == INDEX_NONE, "the status line repeats the banner");
}
