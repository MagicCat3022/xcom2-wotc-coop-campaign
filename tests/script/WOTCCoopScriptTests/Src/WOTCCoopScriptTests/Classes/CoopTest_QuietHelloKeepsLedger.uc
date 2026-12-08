// The held guest's quiet hello, with its old nonce, gets its slot back as it was: not as a new join, so the numbers of
// the orders the host applied for it stay, and the hold ends.
// Break: AnswerHello takes a quiet hello as a reconnect (SlotConnected forgets the slot's numbers: the host would apply
// its orders sent again a second time).
class CoopTest_QuietHelloKeepsLedger extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local array<byte> Params;

	Net = TestNet();
	HostWithTwoGuests();
	QuietMission();
	SetNow(97);
	class'CoopQuietLink'.static.HostHeard(1);
	SetNow(100);
	class'CoopLedger'.static.SetApplied(1, 9);
	EngineCloses(0);
	Join = new class'CoopJoin';
	Connect(Join, 11);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(11, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Bob", Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	Join.OnRemoteCommand("CoopHello", Params);
	ExpectInt("slot answers", Net.Count("CoopSlotFor"), 3);
	ExpectInts("the answer to the quiet hello", Net.LastInts("CoopSlotFor"), Ints(11, 1));
	ExpectInt("the last order applied for player 1", class'CoopLedger'.static.AppliedSeq(1), 9);
	Expect(!class'CoopQuietLink'.static.Held(1), "the hold lasts after the quiet hello");
}
