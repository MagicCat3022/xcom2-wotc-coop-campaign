// A guest woke from a block that was an announced cutscene, within the cutscene's bound: the host waited for it. The
// guest keeps the connection. Past the bound the block counts as unannounced, and the guest leaves.
// Break: CoopHeartbeat.Covered returns false.
class CoopTest_HeartbeatCoveredWakeKept extends CoopScriptTest;

function Run()
{
	WakeAfterCutscene(200);
	Expect(!class'CoopLink'.default.bTearDownPending, "the guest left the connection after its announced cutscene");
	WakeAfterCutscene(class'CoopHeartbeat'.default.CutsceneSeconds + 1);
	Expect(class'CoopLink'.default.bTearDownPending, "the guest kept the connection after a cutscene past its bound");
}

// A guest that began and ended a cutscene, whose own tick, last beat and cutscene came Seconds earlier, ticks.
function WakeAfterCutscene(int Seconds)
{
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	AgeOwnGame(Seconds);
	class'CoopHeartbeat'.default.CoverAt -= Seconds;
	class'CoopHeartbeat'.static.Tick();
}
