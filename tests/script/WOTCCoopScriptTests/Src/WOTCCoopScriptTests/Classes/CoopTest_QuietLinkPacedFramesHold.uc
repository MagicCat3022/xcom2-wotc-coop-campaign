// While this game's paced turn frames go out and the host answers their batches, its beats wait behind them and the
// count holds; once the answers stop for QuickDeafSeconds, a beat that waited that long is late already, and the
// rejoin starts at once.
// Break: TransferHold ignores the host's answers (no hold), or the hold starts the count again.
class CoopTest_QuietLinkPacedFramesHold extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	QuietMission();
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.bFrames = true;
	class'CoopHistoryPacer'.default.TransferStart = 100;
	class'CoopQuietLink'.static.BeatSent(7);
	SetNow(100.5);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(101.0);
	class'CoopQuietLink'.static.MarkAnswered();
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(101.5);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(102.0);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(102.5);
	class'CoopQuietLink'.static.HostBeat(6);
	Expect(!class'CoopQuietLink'.static.Rejoining(), "the guest left while the host answered its frames 1.5 s ago");
	SetNow(103.1);
	class'CoopQuietLink'.static.HostBeat(6);
	Expect(class'CoopQuietLink'.static.Rejoining(), "no rejoin once the host's answers stopped for 2.1 s");
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopHistoryPacer'.default.bFrames = false;
}
