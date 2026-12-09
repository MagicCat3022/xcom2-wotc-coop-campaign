// After "@connect 127.0.0.1 7878" the test bot's next @waitstrategy or @waittactical waits for host C's join
// (CoopHarness.SwitchState). In run 20261208-205905-test_recenthosts-guzrntwd B's @waitstrategy passed on host A's
// Avenger right after a @connect to C that had failed, and the steps after it ran in A's campaign. The step waits while
// C's join has not come, passes once a join came after the @connect, and fails while CoopLink joins another host (it
// made no attempt at C).
// Break: CoopHarness.SwitchState takes a join from before the @connect, or CoopLink's host alone, as the switch.
class CoopTest_ConnectWaitsForJoin extends CoopScriptTest;

function Run()
{
	class'CoopHarness'.default.ConnectTo = "127.0.0.1:7878";
	class'CoopHarness'.default.ConnectJoins = 2;
	class'CoopHarnessNet'.default.JoinCount = 2;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopLink'.default.GuestPort = 7878;
	ExpectInt("the switch with no join since the @connect", class'CoopHarness'.static.SwitchState(),
		class'CoopHarness'.const.SWITCH_WAITS);

	class'CoopLink'.default.GuestPort = 7778;
	ExpectInt("the switch while CoopLink joins A", class'CoopHarness'.static.SwitchState(),
		class'CoopHarness'.const.SWITCH_NONE);

	class'CoopLink'.default.GuestPort = 7878;
	class'CoopHarnessNet'.default.JoinCount = 3;
	ExpectInt("the switch after C's join", class'CoopHarness'.static.SwitchState(), class'CoopHarness'.const.SWITCH_DONE);

	class'CoopHarness'.default.ConnectTo = "";
	class'CoopHarnessNet'.default.JoinCount = 0;
	class'CoopLink'.default.GuestHost = "";
}
