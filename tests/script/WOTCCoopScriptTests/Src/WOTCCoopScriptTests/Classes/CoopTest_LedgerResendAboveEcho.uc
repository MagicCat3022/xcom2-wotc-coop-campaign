// After a quiet rejoin the guest sends again, in order and marked as sent again, every order above the host's last
// echo, then "CoopRejoined"; an order the host echoed left the ledger with the echo (LedgerNumbersOrders).
// Break: ResendAbove sends nothing again (as @ledgerbreak resend does).
class CoopTest_LedgerResendAboveEcho extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local int From;

	GuestWithSlot();
	QuietMission();
	Net = TestNet();
	Net.bClientConnection = true;
	class'CoopLedger'.static.Send("CoopTokenRequest", IntParam(1));
	class'CoopLedger'.static.Send("CoopFeed", IntParam(1));
	class'CoopLedger'.static.Send("CoopKeptOrder", IntParam(1));
	class'CoopLedger'.static.Echoed(1);
	From = Net.Sent.Length;
	class'CoopLedger'.static.Resend();
	ExpectStr("the numbers sent again", SeqsSent(Net, From), "2:CoopFeed:1 3:CoopKeptOrder:1");
	ExpectStr("the last command", Net.Sent[Net.Sent.Length - 1].Command, "CoopRejoined");
}
