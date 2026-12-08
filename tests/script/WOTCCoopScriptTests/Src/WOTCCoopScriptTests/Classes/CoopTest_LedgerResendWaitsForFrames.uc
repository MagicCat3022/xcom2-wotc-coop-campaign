// An order sent after turn frames reaches the host after them, also when both go out again after a quiet rejoin: the
// orders after a frames entry wait for the host's answer to it ("CoopFramesHave" or "CoopFramesWanted").
// Break: ResendAbove sends on past a frames entry.
class CoopTest_LedgerResendWaitsForFrames extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopLedger Listener;
	local int From;

	GuestWithSlot();
	QuietMission();
	Net = TestNet();
	Net.bClientConnection = true;
	class'CoopTacticalNet'.default.bFramesUnacked = false;
	class'CoopLedger'.static.Send("CoopFeed", IntParam(1));
	class'CoopLedger'.static.Frames(40);
	class'CoopLedger'.static.Send("CoopTokenRelease", IntParam(1));
	From = Net.Sent.Length;
	class'CoopLedger'.static.Resend();
	ExpectStr("sent again before the host's answer", SeqsSent(Net, From), "1:CoopFeed:1 2:frames:1");
	ExpectInt("\"CoopRejoined\" before the frames' answer", Net.Count("CoopRejoined"), 0);
	Listener = new class'CoopLedger';
	Listener.OnRemoteCommand("CoopFramesHave", IntParams(Ints(1, 2)));
	ExpectStr("sent again after the host's answer", SeqsSent(Net, From), "1:CoopFeed:1 2:frames:1 3:CoopTokenRelease:1");
	ExpectInt("\"CoopRejoined\" after the last entry", Net.Count("CoopRejoined"), 1);
}
