// A peer's answer to an older mark does not count for the batch in flight (CoopHistoryPacer.OnMarkAck): the next
// batch waits for the answer to its own mark from every peer.
// Break: OnMarkAck ignores the mark number.
class CoopTest_PacerStaleMark extends CoopScriptTest;

function Run()
{
	class'CoopHistoryPacer'.default.Mark = 4;
	class'CoopHistoryPacer'.default.Awaiting = Ints(1, 2);
	class'CoopHistoryPacer'.static.OnMarkAck(3, 1);
	ExpectInts("peers awaited after player 1 answered mark 3", class'CoopHistoryPacer'.default.Awaiting, Ints(1, 2));
	class'CoopHistoryPacer'.static.OnMarkAck(4, 1);
	ExpectInts("peers awaited after player 1 answered mark 4", class'CoopHistoryPacer'.default.Awaiting, Ints(2));
}
