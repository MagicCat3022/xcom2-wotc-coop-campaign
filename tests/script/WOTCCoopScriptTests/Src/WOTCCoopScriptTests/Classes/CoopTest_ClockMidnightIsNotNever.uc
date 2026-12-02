// The wall clock reads 1 at 00:00:00, so a timestamp taken at midnight is not the "never set" value 0: a mission
// launched at midnight still has its own age.
// Break: CoopMissionLoading.ClockSeconds returns 0 at midnight, and CoopDropWait.Since reads that timestamp as never.
class CoopTest_ClockMidnightIsNotNever extends CoopScriptTest;

function Run()
{
	local int At, Age;

	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 0;
	At = class'CoopDropWait'.static.Clock();
	class'CoopMissionLoading'.default.TestClock = 30;
	Age = class'CoopDropWait'.static.Since(At);
	class'CoopMissionLoading'.default.bTestClock = false;
	Expect(At != 0, "the clock reads 0 at midnight, the value of a timestamp that was never set");
	ExpectInt("seconds from a timestamp taken at midnight to 00:00:30", Age, 29);
}
