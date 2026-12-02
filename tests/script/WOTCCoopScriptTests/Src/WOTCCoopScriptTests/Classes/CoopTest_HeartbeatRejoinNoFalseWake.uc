// A guest sat on the main menu for 100 s, with no host and no beat to send. When the host gives it a slot, its tick
// and last beat start from now: the time without a host was no block.
// Break: CoopHeartbeat.HostJoined sets neither TickAt nor SentAt.
class CoopTest_HeartbeatRejoinNoFalseWake extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	AgeOwnGame(100);
	class'CoopHeartbeat'.static.HostJoined();
	class'CoopHeartbeat'.static.Tick();
	Expect(!class'CoopLink'.default.bTearDownPending, "the guest left the connection it had just joined");
}
