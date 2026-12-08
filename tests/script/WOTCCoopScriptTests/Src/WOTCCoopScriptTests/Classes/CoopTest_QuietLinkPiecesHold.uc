// Over a slow link a batch of this game's paced frames takes longer than QuickDeafSeconds to answer, and its beats wait
// behind it. While the host's beats report a growing count of this game's history pieces, the host reads them and the
// count of a one-way loss holds; once that count stops for QuickDeafSeconds with no answer either, the rejoin starts.
// Break: HostBeat ignores the host's piece count.
class CoopTest_QuietLinkPiecesHold extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	QuietMission();
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.bFrames = true;
	class'CoopHistoryPacer'.default.TransferStart = 100;
	class'CoopQuietLink'.static.BeatSent(7);
	SetNow(101.0);
	class'CoopQuietLink'.static.HostBeat(6, 10);
	SetNow(102.0);
	class'CoopQuietLink'.static.HostBeat(6, 30);
	SetNow(103.0);
	class'CoopQuietLink'.static.HostBeat(6, 50);
	SetNow(104.0);
	class'CoopQuietLink'.static.HostBeat(6, 70);
	SetNow(104.5);
	class'CoopQuietLink'.static.HostBeat(6, 70);
	Expect(!class'CoopQuietLink'.static.Rejoining(), "the guest left while the host took in its pieces 0.5 s ago");
	SetNow(105.0);
	class'CoopQuietLink'.static.HostBeat(6, 70);
	SetNow(105.5);
	class'CoopQuietLink'.static.HostBeat(6, 70);
	SetNow(106.1);
	class'CoopQuietLink'.static.HostBeat(6, 70);
	Expect(class'CoopQuietLink'.static.Rejoining(), "no rejoin once the host took in none of its pieces for 2.1 s");
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopHistoryPacer'.default.bFrames = false;
}
