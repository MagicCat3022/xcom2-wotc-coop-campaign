// The host ignores a "CoopShowProgress" of a slot that is not connected, as it counts it gone: the report of a later
// frame does not keep the host waiting for the show. The same report of a live guest does.
// Control: CoopTest_SharedHungReportNoProgress, the report of a live guest.
// Break: CoopSharedTurn.HostCommand takes a "CoopShowProgress" without the live-guest check.
class CoopTest_SharedProgressFromClosedGuestIgnored extends CoopScriptTest;

function Run()
{
	Stalled();
	class'CoopRole'.default.ConnectedSlots = Ints(2);    // player 1 is not live
	class'CoopSharedTurn'.static.HostCommand("CoopShowProgress", 1, IntParams(Ints(3, 11, 0)), none);
	Expect(class'CoopSharedTurn'.static.ShowWaitOver(), "a report of a guest that is not live counts as progress");

	Stalled();
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopSharedTurn'.static.HostCommand("CoopShowProgress", 1, IntParams(Ints(3, 11, 0)), none);
	Expect(!class'CoopSharedTurn'.static.ShowWaitOver(), "a report of a live guest counts as no progress");
}

// Guest 1's replay showed frame 10 of query 3 and no progress since, 31 s ago.
function Stalled()
{
	SharedShowWait(Ints(1), 100);
	class'CoopSharedTurn'.default.ProgressAt[1] = class'CoopSharedTurn'.static.Now() - 31;
	class'CoopSharedTurn'.default.ProgressFrame[1] = 10;
}
