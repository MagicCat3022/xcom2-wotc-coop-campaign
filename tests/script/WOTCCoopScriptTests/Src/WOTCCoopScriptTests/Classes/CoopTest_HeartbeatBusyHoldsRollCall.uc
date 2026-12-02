// Player 1 announced a movie 100 s ago; its game blocks and cannot answer. A roll call goes out, and player 2
// answers. Once the roll call's time is up, player 1 is still connected: the roll call waits for the movie's end.
// Break: CoopRole.Tick ends the roll call without waiting for a guest whose game announced a phase.
class CoopTest_HeartbeatBusyHoldsRollCall extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	Beat(1, class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	AgeBeat(1, 100);
	class'CoopRole'.static.RollCall();
	AnswerRollCall(2);
	RollCallTimeUp();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
	Expect(class'CoopRole'.default.RollToken != 0, "the roll call ended while player 1's movie plays");
}
