// The guest's status line names what the host announced: "Ann is watching a cutscene." while the host's movie plays in a
// mission, "Ann is loading." while its game loads, and nothing once the host beats with no phase. Off a mission the
// player list says the movie ("Watching a cutscene", CoopActivity), so the line stays empty: the script tests run off a
// mission.
// Break: CoopHeartbeat.Line leaves out the host's load, or says the movie off a mission.
class CoopTest_HeartbeatHostPhaseLine extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	class'CoopStatusLine'.default.bTransferSave = false;
	class'CoopStatusLine'.default.ProgressTotal = 0;
	class'CoopDropWait'.static.Reset();
	Beat(0, class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	ExpectStr("the host's movie line off a mission", class'CoopHeartbeat'.static.Line(), "");
	Beat(0, class'CoopHeartbeat'.const.PHASE_LOADING);
	ExpectText("the status line during the host's load", class'CoopStatusLine'.static.Text(), "Ann is loading.");
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	ExpectStr("the host's phase line after its load", class'CoopHeartbeat'.static.Line(), "");
}
