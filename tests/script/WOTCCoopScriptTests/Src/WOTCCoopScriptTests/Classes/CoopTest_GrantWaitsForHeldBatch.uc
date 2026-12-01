// While the host holds its batches (a campaign send or a guest's load, CoopRoster.HoldMerges), a grant waits for the
// batch and goes out with it once the hold ends (CoopSession.GrantBaton), so the guest's wait for the grant's frames
// (GrantResyncSeconds) never counts the hold.
// Break: GrantBaton grants at once under the hold.
class CoopTest_GrantWaitsForHeldBatch extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopRoster'.default.HoldSince = 0;
	class'CoopTacticalNet'.default.CampaignAckSlots = Ints(1);
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantAfterFlush = false;
	class'CoopSession'.default.bFlushScheduled = true;    // no flush timer: a commandlet has no world to run it

	class'CoopSession'.static.GrantBaton(1);
	Expect(class'CoopSession'.default.bHasBaton, "the host granted the baton while its batch was held");
	Expect(class'CoopSession'.default.bGrantAfterFlush, "the grant does not wait for the held batch");

	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopSession'.static.FlushBatch();
	Expect(!class'CoopSession'.default.bHasBaton, "the grant did not go out with the batch once the hold ended");
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
