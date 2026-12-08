// Turn frames sent again after a quiet rejoin: frames the host's history holds are answered "CoopFramesHave" (the guest
// takes that as their ack), frames it lacks "CoopFramesWanted" (the guest then sends its whole history).
// Break: TakeFrames answers "CoopFramesHave" for frames the history lacks.
class CoopTest_LedgerFramesAnswered extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local int Frames;

	Net = TestNet();
	HostInMission();
	QuietMission();
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	Frames = `XCOMHISTORY.GetNumGameStates();
	SeqIn(1, 4, "frames", Frames, true);
	ExpectInts("the answer to frames the history holds", Net.LastInts("CoopFramesHave"), Ints(1, 4));
	SeqIn(1, 6, "frames", Frames + 3, true);
	ExpectInts("the answer to frames the history lacks", Net.LastInts("CoopFramesWanted"), Ints(1, 6));
	ExpectInt("answers that the history holds the frames", Net.Count("CoopFramesHave"), 1);
}
