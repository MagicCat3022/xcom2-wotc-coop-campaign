// In a mission a guest's connection that closes 3 s after its last beat is a quiet rejoin under way: the host keeps its
// slot and its token, with no roll call, and the transfers to the other guests stop waiting for it.
// Break: HoldClose holds nothing (a roll call starts), or the pacer's peers keep the held guest.
class CoopTest_QuietHoldKeepsSlot extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	QuietMission();
	class'CoopSharedTurn'.default.Holder = 1;
	SetNow(97);
	class'CoopQuietLink'.static.HostHeard(1);
	class'CoopQuietLink'.static.HostHeard(2);
	SetNow(100);
	EngineCloses(0);
	ExpectInt("roll calls", class'CoopRole'.default.RollToken, 0);
	Expect(class'CoopQuietLink'.static.Held(1), "player 1's slot is not held");
	Expect(class'CoopRole'.default.ConnectedSlots.Find(1) != INDEX_NONE, "player 1's slot left the connected slots");
	ExpectInt("the token's holder", class'CoopSharedTurn'.default.Holder, 1);
	ExpectInts("the peers a transfer waits for", class'CoopHistoryPacer'.static.Peers(), Ints(2));
}
