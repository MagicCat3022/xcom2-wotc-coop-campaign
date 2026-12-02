// The host's own game was blocked for SilenceSeconds + 15 (a movie, a load): its last tick and player 1's last beat
// are that old. At the next tick the silence counts from now, so player 1 keeps its connection.
// Break: CoopHeartbeat.Tick judges the partners' silence across this game's own block.
class CoopTest_HeartbeatOwnBlockForgiven extends CoopScriptTest;

function Run()
{
	local int Blocked;

	HostWithTwoGuests();
	Blocked = class'CoopHeartbeat'.default.SilenceSeconds + 15;
	AgeBeat(1, Blocked);
	AgeBeat(2, Blocked);
	class'CoopHeartbeat'.default.TickAt = class'CoopDropWait'.static.Clock() - Blocked;
	class'CoopHeartbeat'.default.SentAt = class'CoopDropWait'.static.Clock() - Blocked;
	class'CoopHeartbeat'.static.Tick();
	ExpectInt("connections after the host's tick", `XCOMNETMANAGER.Connections.Length, 2);
}
