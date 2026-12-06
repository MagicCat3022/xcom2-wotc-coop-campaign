// While this game runs a phase it announced (a map load here), the host may not hear its beats: they wait behind the
// blocked game or its transfer. The count of the host's deafness starts again once the phase is over, so an old beat
// the host has not heard does not drop the host at the first beat after the phase.
// Break: CheckDeaf ignores this game's phases, or counts from before them.
class CoopTest_HeartbeatDeafPhaseKept extends CoopScriptTest;

function Run()
{
	GuestWithSlot();
	class'CoopHeartbeat'.default.MyPhase = class'CoopHeartbeat'.const.PHASE_LOADING;
	class'CoopHeartbeat'.default.MyPhaseAt = class'CoopDropWait'.static.Clock() - 20;
	UnheardBeat(5, 20);
	HostBeatHeard("1:4");
	Expect(!class'CoopLink'.default.bReconnecting, "the guest left during its own map load");
	class'CoopHeartbeat'.default.MyPhase = class'CoopHeartbeat'.const.PHASE_NONE;
	HostBeatHeard("1:4");
	Expect(!class'CoopLink'.default.bReconnecting, "the guest left at the first host beat after its map load");
}
