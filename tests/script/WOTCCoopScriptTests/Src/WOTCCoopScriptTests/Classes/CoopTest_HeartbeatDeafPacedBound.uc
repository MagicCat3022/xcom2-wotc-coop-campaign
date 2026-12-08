// While this game's paced transfer runs, its beats wait behind the batch in flight, so the host hears them late: the
// count to leave waits while the host answers the batches. Once no answer came for DeafSeconds, the link may be lost
// one way during the transfer: the count runs again, and the guest leaves DeafSeconds later.
// Break: CheckDeaf holds for the whole transfer whatever the answers, or ignores the transfer.
class CoopTest_HeartbeatDeafPacedBound extends CoopScriptTest;

function Run()
{
	local int Deaf;

	GuestWithSlot();
	Deaf = class'CoopHeartbeat'.default.DeafSeconds;
	class'CoopHistoryPacer'.static.EndTransfer();
	class'CoopHistoryPacer'.default.bRunning = true;
	class'CoopHistoryPacer'.default.ProgressAt = class'CoopDropWait'.static.Clock() - 2;
	UnheardBeat(5, 30);
	HostBeatHeard("1:4");
	Expect(!class'CoopLink'.default.bReconnecting, "the guest left while the host answered its transfer's batches");
	class'CoopHistoryPacer'.default.ProgressAt = class'CoopDropWait'.static.Clock() - Deaf;
	class'CoopHeartbeat'.default.DeafFrom -= Deaf;    // DeafSeconds pass with no answer
	HostBeatHeard("1:4");
	Expect(class'CoopLink'.default.bReconnecting, "the guest kept a host that answered no batch for DeafSeconds");
	class'CoopHistoryPacer'.static.EndTransfer();
}
