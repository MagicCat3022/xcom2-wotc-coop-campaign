// Players 1 and 2 are connected. Player 1's game froze: its last beat is SilenceSeconds + 1 old, and player 2's is
// fresh. The host's heartbeat closes player 1's connection as the engine closes one, and the roll call that follows
// drops player 1 once player 2 has answered. The test moves the beat and the roll call's end back in place of waiting.
// Break: CoopHeartbeat.IsGone finds no silent guest gone.
class CoopTest_HeartbeatSilentGuestDropped extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	AgeBeat(1, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	ExpectInt("connections after the heartbeat's check", `XCOMNETMANAGER.Connections.Length, 1);
	AnswerRollCall(2);
	RollCallTimeUp();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}
