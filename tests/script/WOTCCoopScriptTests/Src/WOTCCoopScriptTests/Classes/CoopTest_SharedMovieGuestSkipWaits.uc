// A guest whose movie ended while the host still watches tells the host and waits on the screen that names the host
// (CoopSharedMovie.LocalEnd, WaitLine), until the host's list of who still watches is empty.
// Break: LocalEnd on a guest goes on at once, or OnWatching goes on while the host still watches.
class CoopTest_SharedMovieGuestSkipWaits extends CoopSharedMovieFixture;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	GuestWithSlot();
	Net.bClientConnection = true;
	MovieIdle();
	Playing(5, Ints(0, 1));
	class'CoopSharedMovie'.static.LocalEnd();
	ExpectInt("ends told to the host", Net.Count("CoopMovieEnded"), 1);
	ExpectInt("the guest's job after its skip", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_WAITING);
	ExpectStr("the wait line", class'CoopSharedMovie'.static.WaitLine(), "Ann is still watching the cutscene.");
	Receive("CoopMovieWatching", WatchingParams(5, "0"));
	ExpectInt("the guest's job while the host watches", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_WAITING);
	Receive("CoopMovieWatching", WatchingParams(5, ""));
	ExpectInt("the guest's job once nobody watches", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_NONE);
	ExpectInt("movies over", class'CoopSharedMovie'.default.OverCount, 1);
}
