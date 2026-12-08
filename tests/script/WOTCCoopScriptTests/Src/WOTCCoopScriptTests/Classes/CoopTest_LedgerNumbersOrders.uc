// In a mission each order a guest sends to the host goes out right behind a "CoopSeq" with the guest's next number, and
// the guest keeps it until a beat of the host echoes that number or a higher one.
// Break: Send does not number the order (no "CoopSeq"), or Echoed drops entries above the echo.
class CoopTest_LedgerNumbersOrders extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	GuestWithSlot();
	QuietMission();
	Net = TestNet();
	Net.bClientConnection = true;
	class'CoopLedger'.static.Send("CoopTokenRequest", IntParam(1));
	class'CoopLedger'.static.Send("CoopFeed", IntParam(1));
	class'CoopLedger'.static.Send("CoopKeptOrder", IntParam(1));
	ExpectStr("the numbers sent", SeqsSent(Net), "1:CoopTokenRequest:0 2:CoopFeed:0 3:CoopKeptOrder:0");
	ExpectStr("the command right after the first number", Net.Sent[1].Command, "CoopTokenRequest");
	HostBeatHeard("1:0:2");
	ExpectInt("entries kept after the echo of 2", class'CoopLedger'.default.Entries.Length, 1);
	ExpectInt("the entry kept", class'CoopLedger'.default.Entries[0].Seq, 3);
}
