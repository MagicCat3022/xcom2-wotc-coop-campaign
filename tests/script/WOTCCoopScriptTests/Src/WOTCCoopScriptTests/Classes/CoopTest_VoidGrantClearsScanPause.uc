// The host answered yes to a prompt that paused its scan, and the grant waits for a save or a held batch. The asker
// leaves, and the grant is void: the note that the prompt paused the scan goes with it, so the next grant that goes out
// reports no scan stopped.
// Break: OnConnectionClosed or GuestsGone voids the held grant and leaves CoopGeoWatch.bScanPaused set.
class CoopTest_VoidGrantClearsScanPause extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';

	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantAfterFlush = true;
	class'CoopSession'.default.GrantAfterFlushTo = 1;
	class'CoopGeoWatch'.default.bScanPaused = true;
	class'CoopSession'.static.GuestsGone(Ints(1));
	Expect(!class'CoopSession'.default.bGrantAfterFlush, "the held grant to the guest that left still waits");
	Expect(!class'CoopGeoWatch'.default.bScanPaused, "the scan the prompt paused is still noted after the roll call voided the grant");

	BatonPlayers(0);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantAfterFlush = true;
	class'CoopSession'.default.GrantAfterFlushTo = 1;
	class'CoopGeoWatch'.default.bScanPaused = true;
	Session.OnConnectionClosed(-1);
	Expect(!class'CoopSession'.default.bGrantAfterFlush, "the held grant still waits after the connection closed");
	Expect(!class'CoopGeoWatch'.default.bScanPaused, "the scan the prompt paused is still noted after the connection closed");
}
