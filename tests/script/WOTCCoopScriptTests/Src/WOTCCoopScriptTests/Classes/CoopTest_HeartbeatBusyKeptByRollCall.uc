// Player 1 announced a movie 100 s ago; its game blocks and cannot answer. A roll call goes out, and player 2
// answers. Once the roll call's time is up, the roll call ends and player 1 keeps its slot: the heartbeat judges it by
// the movie's bound.
// Break: CoopRole.Tick waits for a guest whose game announced a phase (the roll call does not end), or
// CoopRole.RollCallDone drops it.
class CoopTest_HeartbeatBusyKeptByRollCall extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	Beat(1, class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	AgeBeat(1, 100);
	class'CoopRole'.static.RollCall();
	AnswerRollCall(2);
	RollCallTimeUp();
	ExpectInt("roll call token after the time is up", class'CoopRole'.default.RollToken, 0);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
}
