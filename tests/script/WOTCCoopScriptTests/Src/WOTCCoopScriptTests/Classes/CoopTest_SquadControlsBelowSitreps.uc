// Squad Select's Slot and Player buttons sit right under the mission's REWARDS, and under its sitreps when it has
// some, so they never cover one. Measured in run 20261130-094227-test_squadselect (1080p units): the REWARDS value
// ends at y 288; at y 300 the buttons covered the SITREP header and "The Lost", whose line ends at y 376.
// Break: UIScreenListener_CoopSquadAssign.ControlsY ignores the sitreps, or counts one line for two.
class CoopTest_SquadControlsBelowSitreps extends CoopScriptTest;

function Run()
{
	local int NoSitRep, OneSitRep, TwoSitReps;

	NoSitRep = class'UIScreenListener_CoopSquadAssign'.static.ControlsY("");
	OneSitRep = class'UIScreenListener_CoopSquadAssign'.static.ControlsY("<font color='#bf1e2e'>The Lost</font>");
	TwoSitReps = class'UIScreenListener_CoopSquadAssign'.static.ControlsY(
		"<font color='#bf1e2e'>The Lost</font>\n<font color='#9acbcb'>Low Profile</font>");
	Expect(NoSitRep > 288 && NoSitRep < 320, "no sitreps: the buttons right under REWARDS (y " $ NoSitRep $ ")");
	Expect(OneSitRep > 376, "one sitrep: the buttons under its line (y " $ OneSitRep $ ")");
	Expect(TwoSitReps >= OneSitRep + 28, "two sitreps: the buttons under the second line (y " $ TwoSitReps $ ")");
}
