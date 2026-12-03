// A player's kept action goes out unchanged when the only frames since its confirm are those of kept actions that fired
// first (with 3-4 players, two players queue during one action, and the second one's action follows the first's).
// Any other frame since the confirm drops it: a frame nobody queued, one that came before the first queued action
// began, an action its holder chose after the grant (not a kept one), and the part of an action that began before the
// confirm.
// Break: CoopSharedTurn.PendingMark does not move the mark past the kept actions (the old rule: any frame drops the
// action), or moves it past every range whatever its start (a frame between the confirm and the action stands).
class CoopTest_SharedKeptActionFollowsQueue extends CoopScriptTest;

function Run()
{
	local array<byte> Params;

	SharedTurnGuest(2);
	class'CoopSharedTurn'.default.bPending = true;
	class'CoopSharedTurn'.default.PendingFrames = 508;

	class'CoopSharedTurn'.default.FramesAtGrant = 508;
	Expect(class'CoopSharedTurn'.static.KeptStands(), "no frame since the confirm dropped the action");

	// player 1's kept action went from frame 508 up to length 528 before the grant
	class'CoopSharedTurn'.default.FramesAtGrant = 528;
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "frames of an action nobody told about did not drop the action");
	Params = class'CoopSharedTurn'.static.KeptParams(1, 508, 528);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Expect(class'CoopSharedTurn'.static.KeptStands(), "the frames of a queued action that fired first dropped the action");
	ExpectInt("the mark past one queued action", class'CoopSharedTurn'.static.PendingMark(), 528);

	// two queued actions in a row
	class'CoopSharedTurn'.default.FramesAtGrant = 540;
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "the frames of a second queued action stood before they were told about");
	Params = class'CoopSharedTurn'.static.KeptParams(3, 528, 540);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Expect(class'CoopSharedTurn'.static.KeptStands(), "two queued actions in a row dropped the action");

	// a frame nobody queued between the two
	class'CoopSharedTurn'.default.KeptFrom.Length = 0;
	class'CoopSharedTurn'.default.KeptTo.Length = 0;
	Params = class'CoopSharedTurn'.static.KeptParams(1, 508, 528);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Params = class'CoopSharedTurn'.static.KeptParams(3, 530, 540);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "a frame between two queued actions stood");

	// frames that came before the first queued action began
	class'CoopSharedTurn'.default.KeptFrom.Length = 0;
	class'CoopSharedTurn'.default.KeptTo.Length = 0;
	Params = class'CoopSharedTurn'.static.KeptParams(1, 512, 528);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "a frame before the queued action stood");

	// an action that began before the confirm: part of it came after the confirm
	class'CoopSharedTurn'.default.KeptFrom.Length = 0;
	class'CoopSharedTurn'.default.KeptTo.Length = 0;
	Params = class'CoopSharedTurn'.static.KeptParams(1, 500, 528);
	class'CoopSharedTurn'.static.TakeKept(Params);
	Expect(!class'CoopSharedTurn'.static.KeptStands(), "an action that began before the confirm stood");
}
