// The loading screen's bar knows how much of the host's campaign has arrived: -1 (no bar) while no transfer is counted
// (one under 2048 pieces is not counted), else the share of the pieces that came.
// Break: CoopStatusLine.Fraction divides the other way, shows a finished transfer or counts one that is not running.
class CoopTest_LoadFraction extends CoopScriptTest;

function Run()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 43200;
	class'CoopStatusLine'.static.NoteProgress(0, 0);
	ExpectInt("no transfer", int(class'CoopStatusLine'.static.Fraction() * 100.0), -100);
	class'CoopStatusLine'.static.NoteProgress(512, 2048);
	ExpectInt("a quarter of a transfer", int(class'CoopStatusLine'.static.Fraction() * 100.0), 25);
	class'CoopStatusLine'.static.NoteProgress(2048, 2048);
	ExpectInt("a finished transfer", int(class'CoopStatusLine'.static.Fraction() * 100.0), -100);
	class'CoopStatusLine'.static.NoteProgress(0, 0);
	class'CoopMissionLoading'.default.bTestClock = false;
}
