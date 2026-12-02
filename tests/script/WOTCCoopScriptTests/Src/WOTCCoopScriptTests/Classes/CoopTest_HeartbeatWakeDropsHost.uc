// A guest's game froze for SilenceSeconds - WAKE_MARGIN and announced nothing: its last beat left that long ago, so the
// host counts it as gone or closes it before the guest's next beat arrives. At its first tick the guest leaves the
// connection itself and reconnects, and no longer tracks the host.
// Break: CoopHeartbeat.CheckOwnBlock forgives every block.
class CoopTest_HeartbeatWakeDropsHost extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeOwnGame(class'CoopHeartbeat'.default.SilenceSeconds - class'CoopHeartbeat'.const.WAKE_MARGIN);
	class'CoopHeartbeat'.static.Tick();
	Expect(class'CoopLink'.default.bTearDownPending, "no teardown of the connection after an unannounced block");
	Expect(class'CoopLink'.default.bReconnecting, "the guest does not reconnect after an unannounced block");
	ExpectInt("entries of the host in the heartbeat", class'CoopHeartbeat'.default.Slots.Find(0), INDEX_NONE);
}
