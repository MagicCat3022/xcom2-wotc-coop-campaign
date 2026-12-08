// A shared story movie starts at one moment on every machine (CoopSharedMovie): the host starts StartLeadMs after it
// sent the start, a second plus the slowest round trip, so the command and each machine's announcement arrive first. A
// guest starts that lead less half its own round trip after the command came: the command took about that long.
// Break: CoopSharedMovie.GuestLeadMs adds the half round trip, or StartLeadMs leaves the round trip out.
class CoopTest_SharedMovieLeads extends CoopScriptTest;

function Run()
{
	ExpectInt("the host's lead on a lab link", class'CoopSharedMovie'.static.StartLeadMs(0), 1000);
	ExpectInt("the host's lead with a 120 ms round trip", class'CoopSharedMovie'.static.StartLeadMs(120), 1120);
	ExpectInt("a guest's lead with a 120 ms round trip", class'CoopSharedMovie'.static.GuestLeadMs(1120, 120), 1060);
	ExpectInt("a guest's lead with no round trip", class'CoopSharedMovie'.static.GuestLeadMs(1120, 0), 1120);
}
