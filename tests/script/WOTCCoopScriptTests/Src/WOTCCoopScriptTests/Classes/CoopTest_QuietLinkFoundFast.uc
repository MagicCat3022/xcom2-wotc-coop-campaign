// A beat of the guest that the host has not reported for QuickDeafSeconds (2 s), while the host's beats come every half
// second, starts a quiet rejoin: the connection goes at the next fast tick, and the slot stays.
// Break: HostBeat waits for CoopHeartbeat's DeafSeconds (10 s), or counts from the host's last report.
class CoopTest_QuietLinkFoundFast extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	QuietMission();
	class'CoopQuietLink'.static.BeatSent(7);
	SetNow(100.5);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(101.0);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(101.5);
	class'CoopQuietLink'.static.HostBeat(6);
	SetNow(101.9);
	class'CoopQuietLink'.static.HostBeat(6);
	Expect(!class'CoopQuietLink'.static.Rejoining(), "a lost link found 1.9 s after the beat left");
	SetNow(102.1);
	class'CoopQuietLink'.static.HostBeat(6);
	Expect(class'CoopQuietLink'.static.Rejoining(), "no quiet rejoin 2.1 s after a beat the host did not report");
	Expect(class'CoopQuietLink'.default.bTeardownDue, "the connection does not go");
	ExpectInt("the slot", class'CoopRole'.default.AssignedSlot, 1);
}
