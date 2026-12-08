// A guest starts a shared movie its own lead after the host's start came (CoopSharedMovie.OnStart), when the start
// names it. A start that leaves it out (it was not ready) starts nothing here.
// Break: OnStart ignores the guest's lead, or starts the movie on a guest the start leaves out.
class CoopTest_SharedMovieGuestLead extends CoopSharedMovieFixture;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	GuestWithSlot();
	Net.bClientConnection = true;
	MovieIdle();
	Receive("CoopMovieStart", StartParams(3, Ints(2), Ints(900)));
	ExpectInt("the job after a start without this guest", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_NONE);
	Receive("CoopMovieStart", StartParams(4, Ints(2, 1), Ints(900, 850)));
	ExpectInt("the job after a start with this guest", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_DUE);
	ExpectInt("ms until its start", int((class'CoopSharedMovie'.default.StartAt - class'CoopSharedMovie'.static.Now()) * 1000 + 0.5), 850);
	ExpectInts("who watches", class'CoopSharedMovie'.default.Watching, Ints(0, 2, 1));
	class'CoopSharedMovie'.static.MapUnloads();
}
