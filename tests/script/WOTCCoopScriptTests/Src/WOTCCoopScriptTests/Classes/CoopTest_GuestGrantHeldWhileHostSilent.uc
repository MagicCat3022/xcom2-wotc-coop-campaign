// A guest with the baton has heard nothing from its host for 23 s. It does not give the baton away: the grant waits
// for the batch, and both go out once the host is heard.
// Break: CoopSession.GrantBaton does not ask CoopHeartbeat.HostLive.
class CoopTest_GuestGrantHeldWhileHostSilent extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(1);
	GuestWithSlot();
	class'CoopSession'.default.bHasBaton = true;
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 23);
	class'CoopSession'.static.GrantBaton(0);
	Expect(class'CoopSession'.default.bHasBaton, "the guest gave the baton away while the host may count it as gone");
	Expect(class'CoopSession'.default.bGrantAfterFlush, "the grant does not wait for the host");
	ExpectInt("the receiver of the waiting grant", class'CoopSession'.default.GrantAfterFlushTo, 0);
	ExpectInt("grants sent", Net.Count("CoopBatonGrant"), 0);
}
