// The host's echo stays below turn frames it has not put into its history yet, so the guest keeps them and sends them
// again after a quiet rejoin; once the history holds them, the echo covers them and the orders after them.
// Break: EchoFor ignores frames on their way.
class CoopTest_LedgerEchoWaitsForFrames extends CoopScriptTest;

function Run()
{
	HostRuleset();
	HostInMission();
	QuietMission();
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	SeqIn(1, 4, "frames", `XCOMHISTORY.GetNumGameStates() + 1);
	SeqIn(1, 5, "CoopFeed");
	class'CoopLedger'.static.Fresh(1, "CoopFeed");
	ExpectInt("the echo while frames 4 are on their way", class'CoopLedger'.static.EchoFor(1), 3);
	Submit(NewFrame());
	class'CoopLedger'.static.HistoryApplied();
	ExpectInt("the echo once the history holds frames 4", class'CoopLedger'.static.EchoFor(1), 5);
}
