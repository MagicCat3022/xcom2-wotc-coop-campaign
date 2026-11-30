// A guest who stays away for CoopLink.ReconnectSeconds loses its soldiers to the host until it is back, and the host is
// told. The test moves the wait's end back by ReconnectSeconds in place of waiting that long.
// Break: CoopDropWait.Tick does not end a wait at its time limit, TakeOver leaves the soldiers with the away guest, or
// no toast tells the host.
class CoopTest_DropWaitTimeout extends CoopScriptTest;

function Run()
{
	DropGuestInMission(1);
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended before its time limit");

	class'CoopDropWait'.default.AwaitUntil[1] -= int(class'CoopLink'.default.ReconnectSeconds);
	class'CoopDropWait'.static.Tick();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the wait goes on past its time limit");
	ExpectInt("who gives orders to the away guest's soldiers", class'CoopRole'.static.ControllerOf(1), 0);
	ExpectText("toasts", Toasts(), "Player 2 did not come back in time. You play their soldiers until they are back");
}
