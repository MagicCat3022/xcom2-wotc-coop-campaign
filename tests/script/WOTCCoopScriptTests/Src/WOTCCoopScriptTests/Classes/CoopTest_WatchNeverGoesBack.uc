// The holder's clock stops coming for 5 s while its Geoscape scans: the watcher shows the holder's last clock, a day
// later than the history's. The watcher keeps its clock.
// Break: CoopGeoWatch.WatchTime returns a time earlier than the one shown: the watcher's clock jumps back to the
// holder's last pause.
class CoopTest_WatchNeverGoesBack extends CoopScriptTest;

function Run()
{
	HolderClock(MarchDay(9, 0), 5);
	ExpectTime("the watcher's clock", class'CoopGeoWatch'.static.WatchTime(MarchDay(9, 0), MarchDay(8, 0)),
		MarchDay(9, 0));
}
