// Two batches may be in flight. A peer's answer to a mark older than both counts for neither; its answer to the mark
// before the newest counts for that batch only; its answer to the newest counts for both, since one ordered channel
// brings a peer's answers in order (CoopHistoryPacer.OnMarkAck).
// Break: OnMarkAck ignores the mark number, or an answer to the newest mark leaves its peer awaited for the one before
// (the transfer then waits for an answer that never comes).
class CoopTest_PacerStaleMark extends CoopScriptTest;

function Run()
{
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopHistoryPacer'.default.Mark = 4;
	class'CoopHistoryPacer'.default.Awaiting = Ints(1, 2);
	class'CoopHistoryPacer'.default.Behind = Ints(1, 2);
	class'CoopHistoryPacer'.static.OnMarkAck(2, 1);
	ExpectInts("peers awaited for mark 3 after player 1 answered mark 2", class'CoopHistoryPacer'.default.Behind, Ints(1, 2));
	ExpectInts("peers awaited for mark 4 after player 1 answered mark 2", class'CoopHistoryPacer'.default.Awaiting, Ints(1, 2));
	class'CoopHistoryPacer'.static.OnMarkAck(3, 1);
	ExpectInts("peers awaited for mark 3 after player 1 answered it", class'CoopHistoryPacer'.default.Behind, Ints(2));
	ExpectInts("peers awaited for mark 4 after player 1 answered mark 3", class'CoopHistoryPacer'.default.Awaiting, Ints(1, 2));
	class'CoopHistoryPacer'.static.OnMarkAck(4, 2);
	ExpectInt("peers awaited for mark 3 after player 2 answered mark 4", class'CoopHistoryPacer'.default.Behind.Length, 0);
	ExpectInts("peers awaited for mark 4 after player 2 answered it", class'CoopHistoryPacer'.default.Awaiting, Ints(1));
	class'CoopHistoryPacer'.static.EndTransfer();
}
