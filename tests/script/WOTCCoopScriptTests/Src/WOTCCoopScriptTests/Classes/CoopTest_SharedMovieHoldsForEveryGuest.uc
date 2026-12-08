// The host holds a story movie until every guest it hears is ready (CoopSharedMovie.TickHold): it calls for readiness,
// a guest on its way between maps holds the start, and the start goes out once the last guest is ready.
// Break: TickHold starts the movie once any guest is ready.
class CoopTest_SharedMovieHoldsForEveryGuest extends CoopSharedMovieFixture;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(0, Ints(1, 2));
	MovieIdle();
	class'CoopSharedMovie'.static.Request(BINK, "", 0);
	class'CoopSharedMovie'.static.Tick();
	ExpectInt("readiness calls", Net.Count("CoopMovieCall"), 1);
	Receive("CoopMovieReady", ReadyParams(1, ""));
	Receive("CoopMovieReady", ReadyParams(2, "on its way between maps"));
	class'CoopSharedMovie'.static.Tick();
	ExpectInt("starts while player 2 is on its way", Net.Count("CoopMovieStart"), 0);
	Receive("CoopMovieReady", ReadyParams(2, ""));
	class'CoopSharedMovie'.static.Tick();
	ExpectInt("starts once every guest is ready", Net.Count("CoopMovieStart"), 1);
	ExpectInt("the host's job", class'CoopSharedMovie'.default.Job, class'CoopSharedMovie'.const.JOB_DUE);
	class'CoopSharedMovie'.static.MapUnloads();
}
