// A guest's reconnect deadline is a wall-clock time (map changes reset the game's own clock). A deadline set before
// midnight still counts the seconds left after midnight: one set at 23:59:00 for 600 s has 300 s left at 00:04:00.
// The test stores the deadline one day ahead of the clock, as a deadline from before midnight reads after it.
// Break: CoopLink.ReconnectLeft (CoopDropWait.Since) does not wrap at midnight: the guest would keep reconnecting for a day.
class CoopTest_ReconnectPastMidnight extends CoopScriptTest;

function Run()
{
	local int Seconds;

	class'CoopLink'.default.ReconnectUntil = class'CoopMissionLoading'.static.ClockSeconds() + 300 + 86400;
	Seconds = class'CoopLink'.static.ReconnectLeft();
	Expect(Seconds >= 299 && Seconds <= 300, "seconds left to reconnect: " $ Seconds $ ", expected 300");
}
