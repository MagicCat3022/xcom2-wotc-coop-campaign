// A guest's host stops beating with nothing announced: from LATE_BEAT_SECONDS (6 s) of silence the guest's status line
// says "Ann is not responding.", long before SilenceSeconds (25 s) drops the host (CoopHeartbeat.Late, Line). A frozen
// partner showed nothing for those 25 s. A host heard 5 s ago is not late, nor one in an announced history send, nor
// one this game could not hear because its own game was blocked.
// Break: CoopHeartbeat.Late judges at 5 s, ignores the announced phase or this game's own block, or Line does not name
// the late host.
class CoopTest_LateHostLine extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	class'CoopHeartbeat'.default.TickAt = class'CoopDropWait'.static.Clock();
	AgeBeat(0, 5);
	ExpectStr("the host heard 5 s ago", class'CoopHeartbeat'.static.Line(), "");
	AgeBeat(0, 1);
	ExpectStr("the host heard 6 s ago", class'CoopHeartbeat'.static.Line(), "Ann is not responding.");
	AgeOwnGame(5);
	ExpectStr("this game's last tick 5 s ago", class'CoopHeartbeat'.static.Line(), "");
	class'CoopHeartbeat'.default.TickAt = class'CoopDropWait'.static.Clock();
	Beat(0, class'CoopHeartbeat'.const.PHASE_SENDING);
	AgeBeat(0, 10);
	ExpectStr("the host announced a history send 10 s ago", class'CoopHeartbeat'.static.Line(), "");
	HeartbeatIdle();
}
