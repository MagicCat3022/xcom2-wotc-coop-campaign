// At 1 % loss and 60 +- 40 ms of lag the guest's send window fills and its first unacked bunch stops it for seconds.
// While the host holds part of a history of this game and took some of this transfer in, the count waits up to
// DeafSeconds from the last piece; once that runs out the rejoin starts.
// Break: TransferHold waits only QuickDeafSeconds from the last piece.
class CoopTest_QuietLinkDrainHold extends CoopScriptTest;

function Run()
{
	local float T;

	GuestWithSlot();
	QuietMission();
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.bFrames = true;
	class'CoopHistoryPacer'.default.TransferStart = 100;
	class'CoopQuietLink'.static.BeatSent(7);
	SetNow(100.5);
	class'CoopQuietLink'.static.HostBeat(6, 10, 10);
	for (T = 101.0; T < 110.6; T += 0.5)
	{
		SetNow(T);
		class'CoopQuietLink'.static.HostBeat(6, 30, 30);
	}
	Expect(!class'CoopQuietLink'.static.Rejoining(), "the guest left while the host waited for the rest of its history");
	SetNow(111.1);
	class'CoopQuietLink'.static.HostBeat(6, 30, 30);
	Expect(class'CoopQuietLink'.static.Rejoining(), "no rejoin 10.1 s after the host took in its last piece");
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopHistoryPacer'.default.bFrames = false;
}
