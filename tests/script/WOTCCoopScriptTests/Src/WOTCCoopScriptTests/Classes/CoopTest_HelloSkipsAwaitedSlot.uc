// A guest with no claim does not get the slot of a guest the host expects back. The server reopened for a mission that
// waits for players 1 and 2; a new guest says hello first and gets player slot 3. Slot 1 would give it player 1's
// soldiers, and player 1's own claim would then find its slot taken.
// Break: CoopRole.FreeGuestSlot gives the lowest slot that is not connected.
class CoopTest_HelloSkipsAwaitedSlot extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	class'CoopLink'.default.MissionSlots = Ints(1, 2);
	class'CoopLink'.default.bMissionRunning = true;

	Hello(31, 0);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(3));
}
