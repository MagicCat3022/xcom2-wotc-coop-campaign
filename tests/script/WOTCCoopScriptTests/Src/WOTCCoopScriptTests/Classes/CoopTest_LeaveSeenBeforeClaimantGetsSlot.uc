// Player 1, alone on the Avenger, starts its game again, and the new game claims slot 1 while the old connection still
// holds it. The roll call finds player 1 gone and gives slot 1 to the claimant in the same call, so the host has one
// guest again at its next check. A wait for every guest to leave (@waitguests 0, CoopHarness) still sees that moment.
// Break: RollCallDone records no leave in LeaveCounts, so the wait sees one guest throughout.
class CoopTest_LeaveSeenBeforeClaimantGetsSlot extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	class'CoopTacticalNet'.default.HeldSend = "";
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	Hello(11, 1);
	class'CoopRole'.default.LeaveCounts = 0;

	Hello(12, 1);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("guest slots after the roll call", class'CoopRole'.default.ConnectedSlots, Ints(1));
	Expect(class'CoopRole'.static.GuestsReached(0), "the wait for no guests missed player 1's leave");
}
