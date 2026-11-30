// A guest that drops again while it loads the mission, before it watches it, keeps the drop wait it has: the deadline
// does not move. A game that dies on every load attempt does not hold its group past the first ReconnectSeconds. The
// test moves the wait's end 300 s closer in place of waiting that long.
// Break: CoopDropWait.GuestLeft starts a new drop wait for a guest already in one (600 s left again).
class CoopTest_DropAgainKeepsDeadline extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;
	local int Seconds;

	Roster = new class'CoopRoster';
	DropGuestInMission(1);
	class'CoopDropWait'.default.AwaitUntil[1] -= 300;
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	RollCallUnanswered();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended when the guest dropped again while it loads");
	Seconds = class'CoopDropWait'.static.SecondsLeft(1);
	Expect(Seconds <= 300, "seconds the host waits after the second drop: " $ Seconds $ ", expected the first wait's 300 at most");
}
