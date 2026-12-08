// The guest's mission summary (CoopMissionSummaryView) rates the mission as the game's summary does, from the host's
// numbers: no soldier lost and none wounded is FLAWLESS, wounds make it EXCELLENT, a third of the squad lost or
// captured is GOOD, half is FAIR, more is POOR, and a lost mission is POOR whatever the squad.
// Break: RatingLine leaves the captured out of the lost, rates a lost mission from its numbers, or moves a boundary.
class CoopTest_SummaryRating extends CoopScriptTest;

function Run()
{
	local CoopMissionReport.CoopMissionNumbers N;

	N.SoldiersTotal = 6;
	ExpectRating("no soldier lost, none wounded", true, N, "FLAWLESS");
	N.SoldiersInjured = 1;
	ExpectRating("no soldier lost, one wounded", true, N, "EXCELLENT");
	N.SoldiersCaptured = 2;
	ExpectRating("a third captured", true, N, "GOOD");
	N.SoldiersKilled = 1;
	ExpectRating("half lost", true, N, "FAIR");
	N.SoldiersKilled = 2;
	ExpectRating("more than half lost", true, N, "POOR");
	N.SoldiersKilled = 0;
	N.SoldiersCaptured = 0;
	N.SoldiersInjured = 0;
	ExpectRating("a lost mission", false, N, "POOR");
}

function ExpectRating(string What, bool bWon, CoopMissionReport.CoopMissionNumbers N, string Rating)
{
	ExpectStr(What, class'CoopContentTests'.static.PlainText(class'CoopMissionSummaryView'.static.RatingLine(bWon, N)), Rating);
}
