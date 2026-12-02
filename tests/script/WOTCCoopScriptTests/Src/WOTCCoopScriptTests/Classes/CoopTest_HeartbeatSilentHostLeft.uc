// A guest with its slot has heard nothing from its host for SilenceSeconds + 1: the host's game froze. The guest
// leaves the connection (the teardown at its next tick closes it) and reconnects.
// Break: CoopHeartbeat.Watch on a guest leaves a silent host alone.
class CoopTest_HeartbeatSilentHostLeft extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	Expect(class'CoopLink'.default.bTearDownPending, "no teardown of the connection to the silent host");
	Expect(class'CoopLink'.default.bReconnecting, "the guest does not reconnect to the silent host");
}

// A guest of the host "Ann", connected as player 1, nothing heard from the host yet.
static function GuestWithSlot()
{
	HeartbeatIdle();
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopLink'.default.HostPort = 0;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bTearDownPending = false;
	class'CoopLink'.default.ReconnectSeconds = 600;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
}
