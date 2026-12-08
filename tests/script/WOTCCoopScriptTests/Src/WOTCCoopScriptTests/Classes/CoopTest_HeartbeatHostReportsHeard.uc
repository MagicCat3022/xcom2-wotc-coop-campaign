// The host's beat reports the last beat it heard from each connected guest, by number, the last order of it the host
// applied (CoopLedger) and the count of its history pieces the host took in; a beat of a guest it does not count as
// connected is not reported. A guest reads its own
// entry and leaves the connection when its beats go unheard.
// Break: Heard keeps no number (every guest's beats look unheard, and each leaves after DeafSeconds), HeardText
// reports a guest the host does not count as connected, or EchoNumber reads the beat's number.
class CoopTest_HeartbeatHostReportsHeard extends CoopScriptTest;

function Run()
{
	local CoopHeartbeat Listener;

	HostWithTwoGuests();
	Listener = new class'CoopHeartbeat';
	Listener.OnRemoteCommand("CoopBeat", BeatParams(1, 42));
	Listener.OnRemoteCommand("CoopBeat", BeatParams(3, 7));
	class'CoopQuietLink'.static.PiecesWaiting(1, 9);
	ExpectStr("the host's report", class'CoopHeartbeat'.static.HeardText(), "1:42:0:9:9,2:0:0:0:0");
	ExpectInt("the guest's own entry", class'CoopHeartbeat'.static.HeardNumber("1:42:5:9,2:0:0:0", 1), 42);
	ExpectInt("the guest's own echo", class'CoopHeartbeat'.static.EchoNumber("1:42:5:9,2:0:0:0", 1), 5);
	ExpectInt("the guest's own pieces", class'CoopHeartbeat'.static.HeardField("1:42:5:9,2:0:0:0", 1, 3), 9);
	ExpectInt("a guest without an entry", class'CoopHeartbeat'.static.HeardNumber("1:42:5:9,2:0:0:0", 3), -1);
}

static function array<byte> BeatParams(int Slot, int Number)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopHeartbeat'.const.PHASE_NONE, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Number, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("", Params);
	return Params;
}
