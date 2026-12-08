// The guest's mission summary shows the host's numbers: each number the host sends in "CoopMissionReturning"
// (CoopMissionReport.BuildFrom) comes out of Receive in its own field, with the mission's result and its mission.
// Break: Receive reads two numbers in another order than BuildFrom writes them, or drops the objective.
class CoopTest_MissionReportNumbers extends CoopScriptTest;

function Run()
{
	local CoopMissionReport.CoopMissionNumbers Sent, Got;
	local CoopMissionReport.CoopMissionStats NoStats;

	Sent.EnemiesKilled = 5;
	Sent.EnemiesTotal = 6;
	Sent.SoldiersKilled = 1;
	Sent.SoldiersCaptured = 2;
	Sent.SoldiersInjured = 3;
	Sent.SoldiersTotal = 7;
	Sent.CiviliansKilled = 4;
	Sent.CiviliansTotal = 9;
	Sent.Turns = 11;
	Sent.bObjective = true;
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(
		class'CoopMissionReport'.const.RESULT_ABORTED, 42, Sent, "", '', NoStats));
	Got = class'CoopMissionReport'.default.Numbers;
	ExpectInt("the result", class'CoopMissionReport'.default.Result, class'CoopMissionReport'.const.RESULT_ABORTED);
	ExpectInt("the mission", class'CoopMissionReport'.default.Mission, 42);
	ExpectStr("the numbers", class'CoopMissionReport'.static.NumbersText(Got),
		"enemies=5/6 soldiers killed=1 captured=2 injured=3 of 7 civilians killed=4/9 turns=11 objective=1");

	Sent.bObjective = false;
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(
		class'CoopMissionReport'.const.RESULT_SUCCESS, 42, Sent, "", '', NoStats));
	Expect(!class'CoopMissionReport'.default.Numbers.bObjective, "a failed objective arrives as failed");
}
