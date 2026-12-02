// Player 1 announced a load 100 s ago and cannot answer. A restarted game claims slot 1: the roll call waits for
// player 1, as the claim needs its answer, up to the load's bound. Once the load's bound has passed, player 1 is gone
// and the claimant gets slot 1.
// Break: CoopRole.Tick does not wait for a busy guest whose slot a hello claims.
class CoopTest_HeartbeatBusyClaimWaits extends CoopScriptTest;

function Run()
{
	local CoopJoin Join;

	HostWithTwoGuests();
	Beat(1, class'CoopHeartbeat'.const.PHASE_LOADING);
	AgeBeat(1, 100);
	Join = new class'CoopJoin';
	Connect(Join, 21);
	Hello(21, 1);
	AnswerRollCall(2);
	RollCallTimeUp();
	Expect(class'CoopRole'.default.RollToken != 0, "the roll call ended while the claim of slot 1 waits for player 1's load");
	ExpectInts("hellos that wait for the roll call", class'CoopJoin'.default.WaitNonces, Ints(21));

	AgeBeat(1, class'CoopHeartbeat'.static.Bound(class'CoopHeartbeat'.const.PHASE_LOADING));
	RollCallTimeUp();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(-1, 2, 1));
}
