// The Join co-op screen lists at most five hosts (CoopGuestMemory.MAX_HOSTS): with five joined it lists all five; a
// sixth host takes the place of the one joined longest ago.
// Break: the list keeps every host, or drops the newest one past the limit.
class CoopTest_RecentHostsCapped extends CoopScriptTest;

function Run()
{
	local array<CoopGuestMemory.RecentHost> List;

	JoinHost(List, "10.0.0.1", 1, "Ann", "2026-11-21");
	JoinHost(List, "10.0.0.2", 1, "Bob", "2026-11-22");
	JoinHost(List, "10.0.0.3", 1, "Cat", "2026-11-23");
	JoinHost(List, "10.0.0.4", 1, "Dan", "2026-11-24");
	JoinHost(List, "10.0.0.5", 1, "Eve", "2026-11-25");
	ExpectStr("five hosts", HostLabels(class'CoopGuestMemory'.static.Joined(List)),
		"Eve - 10.0.0.5:7778 - last joined 2026-11-25 / Dan - 10.0.0.4:7778 - last joined 2026-11-24"
		$ " / Cat - 10.0.0.3:7778 - last joined 2026-11-23 / Bob - 10.0.0.2:7778 - last joined 2026-11-22"
		$ " / Ann - 10.0.0.1:7778 - last joined 2026-11-21");
	JoinHost(List, "10.0.0.6", 1, "Fay", "2026-11-26");
	ExpectStr("six hosts", HostLabels(class'CoopGuestMemory'.static.Joined(List)),
		"Fay - 10.0.0.6:7778 - last joined 2026-11-26 / Eve - 10.0.0.5:7778 - last joined 2026-11-25"
		$ " / Dan - 10.0.0.4:7778 - last joined 2026-11-24 / Cat - 10.0.0.3:7778 - last joined 2026-11-23"
		$ " / Bob - 10.0.0.2:7778 - last joined 2026-11-22");
}
