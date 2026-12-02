// Player 1 announced a map load and has been silent since, for LoadingSeconds - 10: its game loads. Player 2 beats.
// The host's heartbeat closes no connection.
// Break: CoopHeartbeat.IsGone ignores the phase a guest announced.
class CoopTest_HeartbeatAnnouncedGuestKept extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	Beat(1, class'CoopHeartbeat'.const.PHASE_LOADING);
	AgeBeat(1, class'CoopHeartbeat'.default.LoadingSeconds - 10);
	class'CoopHeartbeat'.static.Watch();
	ExpectInt("connections after the heartbeat's check", `XCOMNETMANAGER.Connections.Length, 2);
	ExpectInt("roll call running", class'CoopRole'.default.RollToken, 0);
}
