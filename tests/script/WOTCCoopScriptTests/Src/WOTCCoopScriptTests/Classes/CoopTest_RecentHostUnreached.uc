// A join that never reached the host's campaign (the host gave a slot, then refused the guest's mods) leaves the Join
// co-op screen as it was.
// Break: CoopGuestMemory.NoteSlot dates the host as joined, or Joined lists hosts that were never joined.
class CoopTest_RecentHostUnreached extends CoopScriptTest;

function Run()
{
	local array<CoopGuestMemory.RecentHost> List;

	JoinHost(List, "10.0.0.1", 1, "Ann", "2026-11-28");
	class'CoopGuestMemory'.static.NoteSlot(List, "10.0.0.2", 7778, false, 1);
	ExpectStr("the JOIN CO-OP screen's hosts", HostLabels(class'CoopGuestMemory'.static.Joined(List)),
		"Ann - 10.0.0.1:7778 - last joined 2026-11-28");
}
