// A guest claims slot 1 and waits for a roll call. Player 1's game answers it, then quits: its connection's close starts
// a new roll call, which player 1 cannot answer. When that roll call ends, the claimant gets slot 1.
// Break: a roll call that replaces a running one keeps that one's answers (CoopRole.RollCall), so player 1 counts as
// there and the claimant gets slot 2.
class CoopTest_HolderAnsweredThenLeft extends CoopScriptTest;

function Run()
{
	local CoopJoin Join;
	local array<byte> Here;

	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	Join = new class'CoopJoin';
	`XCOMNETMANAGER.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 12);
	Hello(12, 1);
	// player 1's "CoopHere"(token, slot)
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopRole'.default.RollToken, Here);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Here);
	class'CoopRole'.static.OnHere(Here);

	EngineCloses(0);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("slots of the hellos", class'CoopJoin'.default.HelloSlots, Ints(-1, 1));
}
