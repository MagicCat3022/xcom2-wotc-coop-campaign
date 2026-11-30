// A guest asks each host for the slot it had there (its soldiers): player 1 with Ann, player 2 with Bob; after both,
// it asks Ann for 1 and Bob for 2, and a host it never joined for any slot (0).
// Break: CoopGuestMemory keeps one slot for all hosts, or a slot with one host replaces the slot with another.
class CoopTest_RecentHostSlotPerHost extends CoopScriptTest;

function Run()
{
	local array<CoopGuestMemory.RecentHost> List;

	JoinHost(List, "10.0.0.1", 1, "Ann", "2026-11-28");
	JoinHost(List, "10.0.0.2", 2, "Bob", "2026-11-29");
	ExpectInt("slot asked of Ann", class'CoopGuestMemory'.static.SlotIn(List, "10.0.0.1", 7778), 1);
	ExpectInt("slot asked of Bob", class'CoopGuestMemory'.static.SlotIn(List, "10.0.0.2", 7778), 2);
	ExpectInt("slot asked of Ann on another port", class'CoopGuestMemory'.static.SlotIn(List, "10.0.0.1", 7878), 0);
}
