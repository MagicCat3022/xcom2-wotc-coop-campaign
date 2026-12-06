// A departure's timer ended its 1 s pause 0.11 s before WorldInfo.RealTimeSeconds had moved on by it (a timer counts the
// frame it was set in), so its function called Hold again 0.89 s into the pause by that clock, as in run
// 20261206-044152-test_login_after_block-ls9l1cqq: the call leaves. A call of the same function before the timer fired
// waits, even with the clock past the pause, so the departure leaves once, when the timer calls it.
// Break: CoopDeparture.Answer decides by the clock (Paused < QuietLeaveSeconds - 0.1 waits): the timer's call 0.89 s in
// waits for a call that never comes, and the player stays on the paused Avenger.
class CoopTest_DepartureLeavesOnItsTimer extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.QuietLeaveSeconds = 1.0;    // the pause a clock check would compare with
	ExpectInt("the call from the departure's timer, 0.89 s into the pause by the clock",
		class'CoopDeparture'.static.Answer('AcceptExit', "the main menu (@mainmenu)", true, false,
			'AcceptExit', "the main menu (@mainmenu)", 0.89),
		class'CoopDeparture'.const.ANSWER_LEAVE);
	ExpectInt("a second call before the departure's timer, 1.05 s into the pause by the clock",
		class'CoopDeparture'.static.Answer('AcceptExit', "the main menu (@mainmenu)", false, false,
			'AcceptExit', "the main menu (@mainmenu)", 1.05),
		class'CoopDeparture'.const.ANSWER_WAIT);
}
