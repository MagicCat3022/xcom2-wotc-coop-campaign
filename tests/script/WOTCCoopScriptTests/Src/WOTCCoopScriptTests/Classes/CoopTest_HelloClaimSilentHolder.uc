// Player 1's game hangs, the player starts the game again and it joins while the hung game's connection still holds
// slot 1. The restarted game claims slot 1 and waits for a roll call, which the hung game does not answer: the
// restarted game gets slot 1.
// Break: a hello that claims a slot a connected guest holds starts no roll call (CoopJoin.WaitForRollCall) and gets a
// free slot at once, so the restarted game gets slot 2.
class CoopTest_HelloClaimSilentHolder extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	Hello(11, 1);

	Hello(12, 1);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(-1, 1));
}
