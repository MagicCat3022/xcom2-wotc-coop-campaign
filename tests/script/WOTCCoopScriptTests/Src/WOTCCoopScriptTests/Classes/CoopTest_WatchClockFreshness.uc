// The holder's last clock is a day later than the history's. At 1 s old the watcher shows it (the holder sends one each
// second); at 3 s old the holder's clock has stopped coming, and the watcher shows the history's. CoopGeoWatch counts
// whole seconds, so neither age is the 2 s limit.
// Break: CoopGeoWatch.FRESH_SECONDS is much longer than the holder's send interval, and the watcher keeps showing a
// clock the holder stopped sending, or it is shorter than that and the watcher drops a clock that is still coming.
class CoopTest_WatchClockFreshness extends CoopScriptTest;

function Run()
{
	HolderClock(MarchDay(9, 3600), 1);
	ExpectTime("the watcher's clock with the holder's clock 1 s old", class'CoopGeoWatch'.static.WatchTime(MarchDay(8, 0), MarchDay(8, 0)),
		MarchDay(9, 3600));
	HolderClock(MarchDay(9, 3600), 3);
	ExpectTime("the watcher's clock with the holder's clock 3 s old", class'CoopGeoWatch'.static.WatchTime(MarchDay(8, 0), MarchDay(8, 0)),
		MarchDay(8, 0));
}
