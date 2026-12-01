// A guest claims slot 1, which player 1's game holds, and waits for a roll call. Player 1's game answers it: it keeps
// slot 1, and the claimant gets slot 2.
// Break: a hello that waited for a roll call gets the slot it claims whether its holder answered or not
// (CoopJoin.AnswerHello after RollCallEnded), so two guests play player 1.
class CoopTest_HelloClaimLiveHolder extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	Hello(11, 1);

	Hello(12, 1);
	class'CoopRole'.default.RollReplies = Ints(1);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(1, 2));
}
