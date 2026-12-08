// A skip ends only the skipper's movie (CoopSharedMovie.LocalEnd). The host whose movie ended while a guest still
// watches waits and tells the guests who still watches; the game goes on when that guest's end comes, and the host tells
// every guest the movie is over.
// Break: LocalEnd ends the movie on every machine at once, or OnEnded keeps the guest in the list.
class CoopTest_SharedMovieHostSkipWaits extends CoopSharedMovieFixture;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(0, Ints(1));
	Net.bServerConnection = true;
	MovieIdle();
	Playing(5, Ints(0, 1));
	class'CoopSharedMovie'.static.LocalEnd();
	ExpectInt("the host's job after its skip", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_WAITING);
	ExpectStr("who still watches, to the guests", LastWatching(Net), "1");
	Receive("CoopMovieEnded", IntParams(Ints(1, 5, 30000)));
	ExpectInt("the host's job after the guest's end", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_NONE);
	ExpectInt("movies over", class'CoopSharedMovie'.default.OverCount, 1);
	ExpectStr("who still watches after the guest's end", LastWatching(Net), "");
}
