// The JOIN CO-OP screen lists the hosts whose campaign this guest reached, the last one first: a guest that joined Ann,
// then Bob, then Ann again sees Ann, then Bob, each with the date of its last join.
// Break: CoopGuestMemory.NoteJoined adds a host at the end of the list, or leaves a host it knows where it is.
class CoopTest_RecentHostsNewestFirst extends CoopScriptTest;

function Run()
{
	local array<CoopGuestMemory.RecentHost> List;

	JoinHost(List, "10.0.0.1", 1, "Ann", "2026-11-27");
	JoinHost(List, "10.0.0.2", 1, "Bob", "2026-11-28");
	JoinHost(List, "10.0.0.1", 1, "Ann", "2026-11-29");
	ExpectStr("the JOIN CO-OP screen's hosts", HostLabels(class'CoopGuestMemory'.static.Joined(List)),
		"Ann - 10.0.0.1:7778 - last joined 2026-11-29 / Bob - 10.0.0.2:7778 - last joined 2026-11-28");
}
