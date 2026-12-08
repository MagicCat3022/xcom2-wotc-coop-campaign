// A guest whose beats the host still heard as its old connection closed gets no hold: the close starts a roll call.
// Its quiet hello on the new connection counts as present at that roll call, so the slot stays when it ends
// (lag60 run 20261208-140253: the slot left 5 s after the quiet hello, and the guest's map loaded again).
// Break: HostRejoin leaves the roll call's replies alone.
class CoopTest_QuietHelloDuringRollCall extends CoopScriptTest;

function Run()
{
	local CoopJoin Join;
	local array<byte> Params;

	TestNet();
	HostWithTwoGuests();
	QuietMission();
	SetNow(100);
	class'CoopQuietLink'.static.HostHeard(1);
	class'CoopQuietLink'.static.HostHeard(2);
	EngineCloses(0);
	Expect(class'CoopRole'.default.RollToken != 0, "no roll call after a close of a guest heard just now");
	Join = new class'CoopJoin';
	Connect(Join, 11);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(11, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Bob", Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	Join.OnRemoteCommand("CoopHello", Params);
	AnswerRollCall(2);
	RollCallTimeUp();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
}
