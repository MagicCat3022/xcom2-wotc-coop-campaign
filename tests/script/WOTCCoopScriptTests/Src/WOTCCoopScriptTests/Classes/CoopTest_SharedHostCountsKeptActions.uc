// Host: the frames of a guest's action count for the players queued behind it only when that action was a kept one
// that fired. An action its holder chose after the grant (the guest's fresh action, or the host's own) is a change the
// queued players did not see, and it drops theirs. The host's own queued action counts the same way.
// Break: CoopSharedTurn.AnnounceReleased announces a range whether or not the action was kept, or never announces one.
class CoopTest_SharedHostCountsKeptActions extends CoopScriptTest;

function Run()
{
	local array<int> Guests;

	Guests.AddItem(1);
	Guests.AddItem(2);
	SharedTurnHost(Guests);
	// the host's player confirmed at length 508 behind player 1, who got the token at 508
	class'CoopSharedTurn'.default.bPending = true;
	class'CoopSharedTurn'.default.PendingFrames = 508;
	class'CoopSharedTurn'.default.LeaseFrom = 508;
	class'CoopSharedTurn'.default.FramesAtGrant = 528;

	class'CoopSharedTurn'.default.bReleasedKept = false;
	class'CoopSharedTurn'.static.AnnounceReleased(1, 528);
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "the frames of a guest's fresh action did not drop the host's action");

	class'CoopSharedTurn'.default.bReleasedKept = true;
	class'CoopSharedTurn'.static.AnnounceReleased(1, 528);
	Expect(class'CoopSharedTurn'.static.KeptStands(), "the frames of a guest's kept action dropped the host's action");
	Expect(!class'CoopSharedTurn'.default.bReleasedKept, "the host kept the guest's kept mark for its next grant");

	// a guest that left holding the token (no slot) announces nothing
	class'CoopSharedTurn'.default.KeptFrom.Length = 0;
	class'CoopSharedTurn'.default.KeptTo.Length = 0;
	class'CoopSharedTurn'.default.bReleasedKept = true;
	class'CoopSharedTurn'.static.AnnounceReleased(class'CoopSharedTurn'.const.NOBODY, 528);
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "a guest that left holding the token counted as a kept action");
}
