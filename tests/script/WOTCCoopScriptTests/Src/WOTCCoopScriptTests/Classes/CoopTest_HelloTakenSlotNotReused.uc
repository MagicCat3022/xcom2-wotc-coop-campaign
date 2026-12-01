// A guest whose slot another guest took while it was away gets a slot of its own. Player 1's connection closed and the
// roll call ended without it; a new guest took slot 1; then player 1's game said hello again (the same nonce), and the
// new guest answered the roll call that hello started.
// Break: the older hello keeps its slot, so player 1's game counts as reconnected to slot 1 and two guests play
// player 1.
class CoopTest_HelloTakenSlotNotReused extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	Hello(41, 0);
	class'CoopJoin'.default.ClosedCount = 1;
	RollCallUnanswered();
	Hello(42, 0);

	Hello(41, 1);
	class'CoopRole'.default.RollReplies = Ints(1);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
}
