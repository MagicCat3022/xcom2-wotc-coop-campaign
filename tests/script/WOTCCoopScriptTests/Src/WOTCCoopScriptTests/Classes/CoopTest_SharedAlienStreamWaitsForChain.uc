// The host sends the aliens' frames only between actions: while the game builds or submits one, the event chain it sets off
// (an interrupt, reaction fire) is not whole in the history, and the guests' replay steps a whole chain at a time.
// Break: CoopSharedTurn.AlienStreamDue drops !bSubmitting.
class CoopTest_SharedAlienStreamWaitsForChain extends CoopScriptTest;

function Run()
{
	AlienTurnHost(Ints(1), Ints(1));
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, true), "the host streamed the aliens' frames while an action was being submitted");
	Expect(class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host did not stream the aliens' frames after the action was submitted");
}
