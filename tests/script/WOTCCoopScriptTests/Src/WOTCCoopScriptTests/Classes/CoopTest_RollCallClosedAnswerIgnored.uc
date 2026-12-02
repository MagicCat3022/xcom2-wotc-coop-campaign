// Players 1 and 2 are connected. Player 1's game froze: the host closes its connection, and the roll call that follows
// goes out on that connection too. Player 1's game wakes and answers, and player 2 answers. The host ignores the answer
// of the closed slot, so the roll call drops player 1.
// Break: CoopRole.OnHere counts an answer from a slot whose connection closed.
class CoopTest_RollCallClosedAnswerIgnored extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	AgeBeat(1, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	AnswerRollCall(1);
	AnswerRollCall(2);
	RollCallTimeUp();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}
