// The host's count of the players a shared turn waits for matches what ends it (AllReady): a guest whose drop wait
// runs counts once, a player who has not pressed End Turn counts only while a soldier of theirs can act, and the turn
// is over for nobody else. The count goes to the guests (the counter on the mission HUD).
// Break: Waited counts a player whose soldiers cannot act, or leaves out the guest the host waits for.
class CoopTest_SharedTurnWaitedFor extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	ExpectInt("players waited for when no soldier can act", class'CoopSharedTurn'.static.Waited(), 0);
	Expect(class'CoopSharedTurn'.static.AllReady(), "the turn waits for players whose soldiers cannot act");
	DropGuestInMission(1);
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopSharedTurn'.default.bTurnActive = true;
	ExpectInt("players waited for with guest 1 dropped", class'CoopSharedTurn'.static.Waited(), 1);
	ExpectInt("the host's count on the counter", class'CoopSharedTurn'.static.StillToFinish(), 1);
	class'CoopSharedTurn'.static.Reset();
}
