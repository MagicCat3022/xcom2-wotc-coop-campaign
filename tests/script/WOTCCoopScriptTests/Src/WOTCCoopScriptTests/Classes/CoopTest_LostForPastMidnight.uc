// A guest counts the time since it lost the host on the wall clock (map changes reset the game's own clock), past
// midnight too: a connection lost at 23:59:00 was lost 5:00 ago at 00:04:00, and the guest's status line says so.
// Break: CoopLink.LostFor (CoopDropWait.Since) does not wrap at midnight (the line reads hours, or 0:00), or
// CoopStatusLine.HostLeftLine gives a time left: the guest reconnects with no time limit.
class CoopTest_LostForPastMidnight extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 86340;
	class'CoopLink'.default.LostAt = class'CoopMissionLoading'.static.ClockSeconds();
	class'CoopMissionLoading'.default.TestClock = 240;
	ExpectInt("seconds since the connection to the host was lost", class'CoopLink'.static.LostFor(), 300);
	ExpectText("the guest's status line", class'CoopStatusLine'.static.HostLeftLine(), "Connection lost 5:00 ago. Reconnecting...");
	class'CoopMissionLoading'.default.bTestClock = false;
	class'CoopLink'.default.LostAt = 0;
}
