// The host's wait for a guest to show an action goes on past ShownWaitSeconds while the guest's replay makes progress,
// and stops once the guest made none for ShownWaitSeconds.
// Break: CoopSharedTurn.ShowWaitOver stops waiting ShownWaitSeconds after the wait began.
class CoopTest_SharedShowWaitOnProgress extends CoopScriptTest;

function Run()
{
	SharedShowWait(Ints(1), 100);
	class'CoopSharedTurn'.default.ProgressAt[1] = class'CoopSharedTurn'.static.Now() - 5;
	Expect(!class'CoopSharedTurn'.static.ShowWaitOver(), "the wait stopped while the guest made progress");
	class'CoopSharedTurn'.default.ProgressAt[1] = class'CoopSharedTurn'.static.Now() - 31;
	Expect(class'CoopSharedTurn'.static.ShowWaitOver(), "the wait goes on after 31 s without progress");
	ExpectInts("the guests the host stopped waiting for", class'CoopSharedTurn'.default.ShownStalled, Ints(1));
}
