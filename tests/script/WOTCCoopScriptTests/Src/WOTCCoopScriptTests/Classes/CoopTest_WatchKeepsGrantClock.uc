// The holder gives control away while it scans. Its last clock came a moment ago; the history has its clock at the
// grant (CoopSession.CommitClock), half an hour later. The watcher, which gets control next, shows the history's
// clock, and its Geoscape runs on from there.
// Break: CoopGeoWatch.WatchTime takes a fresh clock of the holder over the history's: the next holder starts half an
// hour early, and its next pause writes the earlier clock into the history.
class CoopTest_WatchKeepsGrantClock extends CoopScriptTest;

function Run()
{
	HolderClock(MarchDay(7, 36552), 0);
	ExpectTime("the watcher's clock", class'CoopGeoWatch'.static.WatchTime(MarchDay(7, 36552), MarchDay(7, 38352)),
		MarchDay(7, 38352));
}
