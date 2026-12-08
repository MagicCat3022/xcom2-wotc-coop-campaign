// A guest in its launch wait (connected, it loads the mission) counts as ready in a shared turn, like a guest who
// dropped: the others may end the turn, and its soldiers hold position for it until it watches the mission.
// Break: CoopSharedTurn.Waited counts a connected guest whose launch wait runs.
class CoopTest_SharedTurnEndsWithGuestLoading extends CoopScriptTest;

function Run()
{
	HostInMission();
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	class'CoopRole'.static.SlotConnected(1, 0);
	class'CoopSharedTurn'.static.Reset();
	class'CoopSharedTurn'.default.bTurnActive = true;
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host does not wait for the loading guest");
	ExpectInts("the players of the shared turn", class'CoopSharedTurn'.static.Players(), Ints(0, 1));
	ExpectInt("players waited for", class'CoopSharedTurn'.static.Waited(), 0);
	ExpectInt("who gives orders to the loading guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	class'CoopSharedTurn'.static.Reset();
}
