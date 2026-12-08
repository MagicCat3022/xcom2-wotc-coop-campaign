// The guest's status line names the host's load: "Ann is loading." while its game loads, and nothing once the host
// beats with no phase. It never names the host's story movie: that movie plays on the guest too (CoopSharedMovie), and
// off a mission the player list says a movie a player watches alone ("Watching a cutscene", CoopActivity).
// Break: CoopHeartbeat.Line leaves out the host's load, or names the host's movie.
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
