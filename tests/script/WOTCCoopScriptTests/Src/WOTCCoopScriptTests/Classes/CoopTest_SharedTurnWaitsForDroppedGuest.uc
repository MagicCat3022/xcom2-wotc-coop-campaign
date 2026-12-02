// The host does not end a shared turn while it waits for a guest who dropped: that guest's soldiers may still act
// once it is back.
// Break: CoopSharedTurn.AllReady leaves out the guests the host waits for.
class CoopTest_SharedTurnWaitsForDroppedGuest extends CoopScriptTest;

function Run()
{
	DropGuestInMission(1);
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
	class'CoopSharedTurn'.static.MarkReady(0);
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host does not wait for the dropped guest");
	Expect(!class'CoopSharedTurn'.static.AllReady(), "the shared turn ends while the host waits for guest 1");
}
