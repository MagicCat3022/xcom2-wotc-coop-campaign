// A guest's report of a replay at the same frame with an action past its time-out is no progress; a report of a later
// frame, or of a replay whose actions are within their time-outs, is.
// Break: CoopSharedTurn.TakeProgress counts every report of the query as progress.
class CoopTest_SharedHungReportNoProgress extends CoopScriptTest;

function Run()
{
	Stalled();
	class'CoopSharedTurn'.static.TakeProgress(1, 3, 10, true);
	Expect(class'CoopSharedTurn'.static.ShowWaitOver(), "a hung replay at the same frame counts as progress");
	Stalled();
	class'CoopSharedTurn'.static.TakeProgress(1, 2, 11, false);
	Expect(class'CoopSharedTurn'.static.ShowWaitOver(), "a report for an earlier query counts as progress");
	Stalled();
	class'CoopSharedTurn'.static.TakeProgress(1, 3, 11, true);
	Expect(!class'CoopSharedTurn'.static.ShowWaitOver(), "a later frame counts as no progress");
	Stalled();
	class'CoopSharedTurn'.static.TakeProgress(1, 3, 10, false);
	Expect(!class'CoopSharedTurn'.static.ShowWaitOver(), "a replay within its time-outs counts as no progress");
}

// Guest 1's replay showed frame 10 of query 3 and no progress since, 31 s ago.
function Stalled()
{
	SharedShowWait(Ints(1), 100);
	class'CoopSharedTurn'.default.ProgressAt[1] = class'CoopSharedTurn'.static.Now() - 31;
	class'CoopSharedTurn'.default.ProgressFrame[1] = 10;
}
