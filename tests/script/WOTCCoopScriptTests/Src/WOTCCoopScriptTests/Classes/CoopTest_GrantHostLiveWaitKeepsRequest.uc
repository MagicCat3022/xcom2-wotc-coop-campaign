// A guest with the baton has heard nothing from its host for 23 s, and the host's soldier request is granted. The grant
// waits and keeps the request's kind, soldier and work, so the scan stops and its toasts name the request when the grant
// goes out. Nothing goes out while the grant waits.
// Break: the wait of CoopSession.GrantBaton for HostLive does not store the request's kind, soldier and work.
class CoopTest_GrantHostLiveWaitKeepsRequest extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(1);
	GuestWithSlot();
	class'CoopSession'.default.bHasBaton = true;
	class'CoopGeoWatch'.default.bScanPaused = true;    // a scan the prompt paused stays stopped, and StopScan reports it
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	AgeBeat(0, 23);

	class'CoopSession'.static.GrantBaton(0, class'CoopSession'.const.REQUEST_SOLDIER, 7, class'CoopActivity'.const.WORK_LOADOUT);
	ExpectInt("\"CoopScanStopped\" sent while the grant waits", Net.Count("CoopScanStopped"), 0);
	Expect(class'CoopGeoWatch'.default.bScanPaused, "the scan stopped while the grant waits");
	ExpectInt("the request's kind", class'CoopSession'.default.GrantAfterFlushKind, class'CoopSession'.const.REQUEST_SOLDIER);
	ExpectInt("the request's soldier", class'CoopSession'.default.GrantAfterFlushSoldier, 7);
	ExpectInt("the request's work", class'CoopSession'.default.GrantAfterFlushWork, class'CoopActivity'.const.WORK_LOADOUT);
	class'CoopSession'.default.bGrantAfterFlush = false;
	class'CoopGeoWatch'.default.bScanPaused = false;
}
