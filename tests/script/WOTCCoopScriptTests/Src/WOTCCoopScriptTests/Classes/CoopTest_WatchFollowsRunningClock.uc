// A watcher on the Geoscape while the holder's Geoscape runs: the holder's clock came a moment ago and is a day later
// than the history's, which the holder writes only as its Geoscape pauses. The watcher shows the holder's clock.
// Break: CoopGeoWatch.WatchTime leaves the holder's clock out: the watcher's Geoscape stands at the holder's last
// pause while the holder scans.
class CoopTest_WatchFollowsRunningClock extends CoopScriptTest;

function Run()
{
	HolderClock(MarchDay(9, 3600), 0);
	ExpectTime("the watcher's clock", class'CoopGeoWatch'.static.WatchTime(MarchDay(8, 3600), MarchDay(8, 0)),
		MarchDay(9, 3600));
}
