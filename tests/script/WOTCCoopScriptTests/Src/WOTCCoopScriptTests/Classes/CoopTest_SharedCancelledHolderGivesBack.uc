// A player who cancelled its order while the token was on its way gives the token back at its first decision point: it
// has nothing to do with it.
// Break: CoopSharedTurn.ReturnReason keeps a token for a player who cancelled its order (the other player waits for the
// idle time).
class CoopTest_SharedCancelledHolderGivesBack extends CoopScriptTest;

function Run()
{
	SharedTurnGuest(1);
	KeepOrder(12);
	class'CoopSharedTurn'.static.CancelKept("Escape");
	ExpectStr("why the holder gives the token back", class'CoopSharedTurn'.static.ReturnReason(1),
		"its player cancelled its kept action");
}
