// The guest's status line names what the host announced: "Ann is watching a cutscene." while the host's movie plays,
// "Ann is loading." while its game loads, and neither once the host beats with no phase.
// Break: CoopHeartbeat.Line leaves out the host's phase.
class CoopTest_HeartbeatHostPhaseLine extends CoopScriptTest;

function Run()
{
	class'CoopTest_HeartbeatSilentHostLeft'.static.GuestWithSlot();
	class'CoopStatusLine'.default.bTransferSave = false;
	class'CoopStatusLine'.default.ProgressTotal = 0;
	class'CoopDropWait'.static.Reset();
	Beat(0, class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	ExpectText("the status line during the host's movie", class'CoopStatusLine'.static.Text(), "Ann is watching a cutscene.");
	Beat(0, class'CoopHeartbeat'.const.PHASE_LOADING);
	ExpectText("the status line during the host's load", class'CoopStatusLine'.static.Text(), "Ann is loading.");
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	ExpectStr("the host's phase line after its load", class'CoopHeartbeat'.static.Line(), "");
}
