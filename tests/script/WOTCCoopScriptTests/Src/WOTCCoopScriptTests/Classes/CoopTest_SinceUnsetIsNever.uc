// A timestamp field no code has set holds 0 (a guest's CoopSharedTurn.ProgressSentAt before its first CoopShowProgress).
// CoopDropWait.Since reads 0 as older than any wait or limit, at every time of day. The clocks tried are the 12 h
// limit of Since's range (43200), one second past it (43201) and 13:00 (46800, where the shared-turn show waits ran
// to their 30 s limit).
// Break: CoopDropWait.Since folds 0 like a reading: from 12:00:01 on it returns a negative age, and a check that
// waits for "at least N seconds since" never holds.
class CoopTest_SinceUnsetIsNever extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	AgeAt(43200);
	AgeAt(43201);
	AgeAt(46800);
	class'CoopMissionLoading'.default.bTestClock = false;
}

function AgeAt(int Clock)
{
	local int Age;

	class'CoopMissionLoading'.default.TestClock = Clock;
	Age = class'CoopDropWait'.static.Since(0);
	Expect(Age >= 3600, "age of an unset timestamp at clock second " $ Clock $ ": " $ Age $ ", expected at least 3600");
}
