// The guest's sends stop reaching the host while the host's beats still arrive (live game 2026-12-05: the host closed
// the guest after 26 s, and the guest waited with nothing on screen). Each host beat reports the last beat it heard
// from each guest. A beat of this guest the host has not heard for DeafSeconds makes the guest leave the connection and
// reconnect, with the reason on its screen; a beat the host reported as heard counts no more, however old.
// Break: CheckDeaf counts from a beat the host reported, reads another guest's report, or never drops the host.
class CoopTest_HeartbeatDeafHostLeft extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	class'CoopHistoryPacer'.default.bRunning = false;
	UnheardBeat(3, 30);
	UnheardBeat(5, class'CoopHeartbeat'.default.DeafSeconds - 1);
	HostBeatHeard("2:9,1:4");
	Expect(!class'CoopLink'.default.bReconnecting, "the guest left over a beat the host reported as heard");
	ExpectInt("beats the host has not heard", class'CoopHeartbeat'.default.Unheard.Length, 1);
	class'CoopHeartbeat'.default.UnheardAt[0] -= 1;
	HostBeatHeard("2:9,1:4");
	Expect(class'CoopLink'.default.bTearDownPending, "no teardown of the connection the host stopped hearing");
	Expect(class'CoopLink'.default.bReconnecting, "the guest does not reconnect when the host stops hearing it");
	ExpectStr("the reason on the guest's screen", class'CoopLink'.default.DropReason, "Ann" @ class'CoopHeartbeat'.const.DEAF_REASON);
	ExpectInt("how the guest lost the host", class'CoopLink'.default.DropHow, class'CoopMissionLoading'.const.LEFT_HERE);
	ExpectInt("entries of the host in the heartbeat", class'CoopHeartbeat'.default.Slots.Find(0), INDEX_NONE);
}
