// A guest whose drop wait ran out gets no new wait when it comes back, nor when it drops again before it watches the
// mission: the host plays its soldiers on. A game that dies on every load attempt does not hold its group again with
// each reconnect. The test moves the wait's end back by ReconnectSeconds in place of waiting that long.
// Break: CoopDropWait.SlotJoined gives the returning guest a launch wait, or TakeOver does not mark the wait spent.
class CoopTest_NoWaitAfterTimeout extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	Roster = new class'CoopRoster';
	DropGuestInMission(1);
	class'CoopDropWait'.default.AwaitUntil[1] -= int(class'CoopLink'.default.ReconnectSeconds);
	class'CoopDropWait'.static.Tick();
	class'CoopRole'.static.SlotConnected(1, 0);
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the host waits again for the guest whose wait ran out, once it reconnects");

	RollCallUnanswered();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the host waits again for the guest whose wait ran out, once it drops again");
	ExpectInt("who gives orders to the guest's soldiers", class'CoopRole'.static.ControllerOf(1), 0);
}
