// The holder's last clock came 30 s ago, and the history is a week earlier: the host loaded an earlier save since. The
// watcher shows the history's clock.
// Break: CoopGeoWatch.WatchTime takes the holder's last clock whatever its age: the watcher shows a week the campaign
// never had, and its Geoscape runs on from there once it gets control.
class CoopTest_WatchIgnoresOldClock extends CoopScriptTest;

function Run()
{
	HolderClock(MarchDay(12, 0), 30);
	ExpectTime("the watcher's clock", class'CoopGeoWatch'.static.WatchTime(MarchDay(5, 0), MarchDay(5, 0)),
		MarchDay(5, 0));
}
