// The host's button that ends a launch wait names the guest it waits for ("Start without Bob") and says "Start without
// them" when two or more launch waits run; a drop wait has its own button and is not counted. A name with markup shows as
// text.
// Break: StartWithoutText counts a drop wait, always says "them", or puts the name in unescaped.
class CoopTest_StartWithoutText extends CoopScriptTest;

function Run()
{
	HostInMission();
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerNames[2] = "Cy";
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	ExpectStr("the button with one launch wait", class'CoopDropWait'.static.StartWithoutText(), "Start without Bob");
	class'CoopDropWait'.static.Await(2, class'CoopDropWait'.const.KIND_DROP, "dropped");
	ExpectStr("the button with a launch wait and a drop wait", class'CoopDropWait'.static.StartWithoutText(), "Start without Bob");
	class'CoopDropWait'.static.Await(2, class'CoopDropWait'.const.KIND_LAUNCH, "joined the running mission");
	ExpectStr("the button with two launch waits", class'CoopDropWait'.static.StartWithoutText(), "Start without them");
	class'CoopDropWait'.static.Reset();
	class'CoopRoster'.default.PlayerNames[1] = "A<b>&";
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1));
	ExpectStr("the button for a name with markup", class'CoopDropWait'.static.StartWithoutText(), "Start without A&lt;b&gt;&amp;");
	class'CoopDropWait'.static.Reset();
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
