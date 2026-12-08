// The guest's old connection closes while its quiet rejoin runs: it keeps its slot, with no "host left" screen and no
// teardown; the host's slot answer ends the rejoin with no toast, and the ledger goes out again.
// Break: OnConnectionClosed takes the close as a lost host, or "CoopSlotFor" ignores the slot this game holds already.
class CoopTest_QuietRejoinGuestKeepsSlot extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local int From;

	GuestWithSlot();
	QuietMission();
	Net = TestNet();
	Net.bClientConnection = true;
	Join = new class'CoopJoin';
	Net.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopLedger'.static.Send("CoopFeed", IntParam(1));
	class'CoopQuietLink'.static.BeatSent(7);
	class'CoopQuietLink'.static.Begin(2.1, 6);
	class'CoopQuietLink'.static.Teardown();
	ExpectInt("the slot after the old connection closed", class'CoopRole'.default.AssignedSlot, 1);
	Expect(!class'CoopLink'.default.bTearDownPending, "the guest tears down as for a lost host");
	Net.bClientConnection = true;
	From = Net.Sent.Length;
	Join.OnRemoteCommand("CoopSlotFor", IntParams(Ints(class'CoopJoin'.static.MyNonce(), 1)));
	Expect(!class'CoopQuietLink'.static.Rejoining(), "the rejoin lasts after the host's slot answer");
	ExpectStr("the ledger sent again", SeqsSent(Net, From), "1:CoopFeed:1");
	ExpectStr("toasts", Toasts(), "");
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bForcePending = false;
}
