// A holder whose kept order the rules dropped hears why, with the game's negative cue. It keeps the token to give
// the order again, unless another player waits: then the token goes to that player first.
// Break: CoopSharedTurn.DropPending drops the order with no notice, gives the token back with nobody waiting, or keeps
// it while another player waits.
class CoopTest_SharedDroppedKeptGivesBack extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	KeepOrder(12);
	class'CoopSharedTurn'.default.Queue.Length = 0;
	class'CoopSharedTurn'.static.GrantLocal();
	class'CoopSharedTurn'.static.DropPending(false);
	ExpectStr("the notices", Toasts(), "The situation changed. Give the order again.");
	Expect(!class'CoopSharedTurn'.default.bGiveBack, "the holder gives the token back with nobody waiting");

	KeepOrder(12);
	class'CoopSharedTurn'.default.Queue.Length = 0;
	class'CoopSharedTurn'.static.GrantLocal();
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.DropPending(false);
	ExpectStr("why the holder gives the token back", class'CoopSharedTurn'.static.ReturnReason(0),
		"its kept action was dropped and player 1 waits");
	class'CoopRoster'.default.Toasts.Length = 0;
}
