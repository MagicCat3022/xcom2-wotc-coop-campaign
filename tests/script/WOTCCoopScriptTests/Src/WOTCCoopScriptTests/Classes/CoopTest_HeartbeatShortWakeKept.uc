// A guest's game froze for SilenceSeconds - WAKE_MARGIN - 1 and announced nothing: the host has not counted it as gone
// yet and its next beat arrives in time. The guest keeps the connection, and the host's silence counts from now.
// Break: CoopHeartbeat.CheckOwnBlock drops the host at SilenceSeconds - WAKE_MARGIN - 1.
class CoopTest_HeartbeatShortWakeKept extends CoopScriptTest;

function Run()
{
	local int i;

	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeOwnGame(class'CoopHeartbeat'.default.SilenceSeconds - class'CoopHeartbeat'.const.WAKE_MARGIN - 1);
	class'CoopHeartbeat'.static.Tick();
	Expect(!class'CoopLink'.default.bTearDownPending, "the guest left the connection after a block the host forgives");
	i = class'CoopHeartbeat'.default.Slots.Find(0);
	Expect(i != INDEX_NONE, "the guest stopped tracking the host");
	Expect(class'CoopDropWait'.static.Since(class'CoopHeartbeat'.default.HeardAt[i]) <= 1,
		"the host's silence did not restart after the block");
}
