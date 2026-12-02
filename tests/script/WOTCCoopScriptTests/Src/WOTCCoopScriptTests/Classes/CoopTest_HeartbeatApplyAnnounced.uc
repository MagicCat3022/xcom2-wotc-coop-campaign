// A guest receives the mark of a large transfer's last batch: the engine applies the history once its last piece is
// in, and the guest's game blocks meanwhile. The guest tells its host first: a beat with the apply's phase goes out
// with the mark's answer.
// Break: CoopTacticalNet's mark handler announces no apply.
class CoopTest_HeartbeatApplyAnnounced extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopTacticalNet Listener;
	local array<byte> Params;

	class'CoopTest_HeartbeatSilentHostLeft'.static.GuestWithSlot();
	Net = TestNet();
	Listener = new class'CoopTacticalNet';
	Listener.OnRemoteCommand("CoopHistoryMark", IntParams(Ints(7, 20000, 20000)));
	ExpectInt("phase of the guest", class'CoopHeartbeat'.default.MyPhase, class'CoopHeartbeat'.const.PHASE_APPLYING);
	Params = Net.LastParams("CoopBeat");
	ExpectInt("beats sent", Net.Count("CoopBeat"), 1);
	ExpectInt("beat's slot", class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params), 1);
	ExpectInt("beat's phase", class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params),
		class'CoopHeartbeat'.const.PHASE_APPLYING);
}
