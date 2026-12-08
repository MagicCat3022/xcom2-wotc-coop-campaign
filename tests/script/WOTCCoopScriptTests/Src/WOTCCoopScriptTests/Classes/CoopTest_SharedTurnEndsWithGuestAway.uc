// A guest who dropped counts as ready in a shared turn: the host's End Turn ends the turn. The guest's soldiers hold
// position for it: the host does not take them, and the drop wait goes on with no time limit.
// Break: CoopSharedTurn.Waited counts a guest whose drop wait runs (the turn waits for a player who is not there), or
// the drop hands the guest's soldiers to the host.
class CoopTest_SharedTurnEndsWithGuestAway extends CoopScriptTest;

function Run()
{
	DropGuestInMission(1);
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
	class'CoopSharedTurn'.static.MarkReady(0);
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host stopped waiting for the dropped guest");
	Expect(class'CoopSharedTurn'.static.AllReady(), "the shared turn waits for guest 1, who dropped");
	ExpectInt("who gives orders to the dropped guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	class'CoopSharedTurn'.static.Reset();
}
