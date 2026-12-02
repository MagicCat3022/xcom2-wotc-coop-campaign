// A guest woke from a 30 s block it did not announce. Its first call is Begin of a cutscene, before any tick: the block
// is judged before the new phase can cover it, so the guest leaves the connection.
// Break: CoopHeartbeat.Begin does not call CheckOwnBlock.
class CoopTest_HeartbeatWakeBeginNoCover extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeOwnGame(30);
	class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopHeartbeat'.static.Tick();
	Expect(class'CoopLink'.default.bTearDownPending, "the cutscene that began after the block covered it");
}
