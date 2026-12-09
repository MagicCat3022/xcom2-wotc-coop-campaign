// The native DLL's counts of the link reach the log where the link matters. A guest whose host sent no beat for
// LATE_BEAT_SECONDS logs them at its heartbeat's tick, with that reason. A guest that leaves because the host stopped
// hearing it, a guest whose host went silent, and a host that closes a silent guest log them first, each with its
// reason.
// Break: CoopHeartbeat.Tick hands TickNetStat no stall (Stall), or CheckDeaf, HostGone or GuestGone leave without
// LogNetStat.
class CoopTest_HeartbeatNetStatLogged extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	CountLink();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, class'CoopHeartbeat'.const.LATE_BEAT_SECONDS + 1);
	class'CoopHeartbeat'.static.Tick();
	ExpectStr("the netstat logged at the tick with a late host", class'CoopNative'.default.LastNetLog,
		"the host sent no beat for" @ (class'CoopHeartbeat'.const.LATE_BEAT_SECONDS + 1) @ "s");

	GuestWithSlot();
	CountLink();
	class'CoopHistoryPacer'.default.bRunning = false;
	UnheardBeat(5, class'CoopHeartbeat'.default.DeafSeconds);
	HostBeatHeard("1:4");
	Expect(class'CoopLink'.default.bReconnecting, "the guest does not reconnect when the host stops hearing it");
	ExpectStr("the netstat logged at the deaf host's leave", class'CoopNative'.default.LastNetLog,
		"the host has not heard this game for" @ class'CoopHeartbeat'.default.DeafSeconds @ "s while its beats arrive");

	GuestWithSlot();
	CountLink();
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	ExpectStr("the netstat logged at the silent host's leave", class'CoopNative'.default.LastNetLog,
		"no word from the host for" @ (class'CoopHeartbeat'.default.SilenceSeconds + 1) @ "s");

	HostWithTwoGuests();
	CountLink();
	AgeBeat(1, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	ExpectStr("the netstat logged at the silent guest's close", class'CoopNative'.default.LastNetLog,
		"no word from player 1 for" @ (class'CoopHeartbeat'.default.SilenceSeconds + 1) @ "s");
}

// This game's DLL counts the link and answers "netstat"; no netstat in the log yet
static function CountLink()
{
	class'CoopNative'.default.StatusLine = "coopnative 1 version=0.3.1 exe=steam-8270065 safe=0 features=crash,netstat";
	class'CoopNative'.default.TestNetStat = "coopnative netstat on=netstat n=1 waiting=0 readfail=0" $ Chr(10)
		$ "ch=2 conn=1e374000 st=3 open=1 sent=40 recv=38 naks=0 resent=0 saved=0 timed=0 readfail=0 out=0 unacked=0"
		@ "oldest=0 q=0 in=0 deafms=0 heard=7000 rtt=120";
	class'CoopNative'.default.NetLoggedAt = 0;
	class'CoopNative'.default.NetReadFails = 0;
	class'CoopNative'.default.LastNetLog = "";
}
