// The host applies an order whose number is above the last it applied for that player, and drops one at or below it:
// an order sent again after a quiet rejoin, which it applied before its answer was lost. An order with no number applies.
// Break: Fresh does not compare numbers (as @ledgerbreak dedupe does), or compares them across players.
class CoopTest_LedgerHostDropsApplied extends CoopScriptTest;

function Run()
{
	HostInMission();
	QuietMission();
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	SeqIn(1, 5, "CoopFeed");
	Expect(class'CoopLedger'.static.Fresh(1, "CoopFeed"), "the host dropped order 5 of player 1, the first it got");
	SeqIn(1, 5, "CoopFeed");
	Expect(!class'CoopLedger'.static.Fresh(1, "CoopFeed"), "the host applied order 5 of player 1 twice");
	SeqIn(2, 3, "CoopFeed");
	Expect(class'CoopLedger'.static.Fresh(2, "CoopFeed"), "order 3 of player 2 dropped for player 1's 5");
	Expect(class'CoopLedger'.static.Fresh(1, "CoopFeed"), "an order with no number dropped");
}
