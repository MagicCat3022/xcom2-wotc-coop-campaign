// Player 1 announced a movie CutsceneSeconds + 1 ago and has been silent since: no movie lasts that long, so its game
// hangs. The host's heartbeat closes player 1's connection.
// Break: CoopHeartbeat.IsGone lets an announced phase hold without a bound.
class CoopTest_HeartbeatPhaseBound extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	Beat(1, class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	AgeBeat(1, class'CoopHeartbeat'.default.CutsceneSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	ExpectInt("connections after the heartbeat's check", `XCOMNETMANAGER.Connections.Length, 1);
}
