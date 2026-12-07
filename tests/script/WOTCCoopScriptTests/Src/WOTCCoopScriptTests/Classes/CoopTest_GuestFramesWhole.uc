// A guest's turn frames go to the host as a partial history, which the host applies on the history data it sent last.
// While the host announces a whole history send (PHASE_SENDING), or has written one ("CoopWholeNext") that has not
// arrived here, they go as this game's whole history: the host's whole send replaces that data, and a partial history
// built before it does not apply (runs 20261207-042911 and -054118 of test_relay_rejoin: "Base size mismatch" on the
// host). Once the host's history is in, they go as a partial history again.
// Break: CoopTacticalNet.WholeInstead ignores the host's announced send, or the whole history it wrote ("CoopWholeNext").
class CoopTest_GuestFramesWhole extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopTacticalNet Listener;
	local array<byte> NoParams;

	Net = TestNet();
	Net.bClientConnection = true;
	GuestWithSlot();
	class'CoopModCheck'.default.bHaveResult = false;
	class'CoopTacticalNet'.static.HostConnected();
	Listener = new class'CoopTacticalNet';
	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	class'CoopTacticalNet'.static.SendTurnFrames("");
	ExpectInt("partial histories sent with no send of the host", Net.PartialSends, 1);
	ExpectInt("whole histories sent with no send of the host", Net.HistorySends, 0);

	Beat(0, class'CoopHeartbeat'.const.PHASE_SENDING);
	class'CoopTacticalNet'.static.SendTurnFrames("");
	ExpectInt("whole histories sent while the host announced its send", Net.HistorySends, 1);

	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	Listener.OnRemoteCommand("CoopWholeNext", NoParams);
	class'CoopTacticalNet'.static.SendTurnFrames("");
	ExpectInt("whole histories sent while the host's history is on its way", Net.HistorySends, 2);

	Listener.OnReceiveHistory(`XCOMHISTORY, `XEVENTMGR);
	class'CoopTacticalNet'.static.SendTurnFrames("");
	ExpectInt("partial histories sent once the host's history is in", Net.PartialSends, 2);
	ExpectInt("whole histories sent once the host's history is in", Net.HistorySends, 2);
}
