// The guest's return flight (CoopBriefingEnd) lists the host's statistics: the operation, the mission template and each
// statistic the host sends in "CoopMissionReturning" (CoopMissionReport.BuildFrom) come out of Receive in their own
// fields, and a report from a host that sends none of them leaves them empty, not the last mission's.
// Break: Receive reads two statistics in another order than BuildFrom writes them, drops the records, or keeps the
// last report's statistics when a report has none.
class CoopTest_ReturnFlightStats extends CoopScriptTest;

function Run()
{
	local CoopMissionReport.CoopMissionNumbers Numbers;
	local CoopMissionReport.CoopMissionStats Sent;
	local array<byte> Params, Ints;
	local int i;

	Sent.Shots = "62.50%";
	Sent.Damage = "4.20";
	Sent.Kills = "0.75";
	Sent.Cover = "30.00%";
	Sent.Records = 5;
	Sent.MostDamage = "Sgt. Ann";
	Sent.MostShots = "Cpl. Bob";
	Sent.MostUnderFire = "Sqd. Cat";
	Sent.MovedFurthest = "Pvt. Dan";
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(
		class'CoopMissionReport'.const.RESULT_SUCCESS, 42, Numbers, "Operation Test", 'RecoverItem', Sent));
	ExpectStr("the operation", class'CoopMissionReport'.default.OpName, "Operation Test");
	ExpectStr("the mission template", string(class'CoopMissionReport'.default.MissionType), "RecoverItem");
	ExpectStr("the statistics", class'CoopMissionReport'.static.StatsText(class'CoopMissionReport'.default.Stats),
		"shots=62.50% damage=4.20 kills=0.75 cover=30.00% records=5 most damage=Sgt. Ann most shots=Cpl. Bob"
		@ "most under fire=Sqd. Cat moved furthest=Pvt. Dan");
	// a host without the return flight's part: its message ends after the result, the mission and the ten numbers
	for (i = 0; i < 12; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(0, Ints);
	}
	Params = class'CoopMissionReport'.static.BuildFrom(class'CoopMissionReport'.const.RESULT_FAILED, 43, Numbers, "", '', Sent);
	Params.Length = Ints.Length;
	class'CoopMissionReport'.static.Receive(Params);
	ExpectInt("the short report's result", class'CoopMissionReport'.default.Result, class'CoopMissionReport'.const.RESULT_FAILED);
	ExpectStr("the short report's operation", class'CoopMissionReport'.default.OpName, "");
	ExpectStr("the short report's statistics", class'CoopMissionReport'.static.StatsText(class'CoopMissionReport'.default.Stats),
		"shots=-- damage=-- kills=-- cover=-- records=0 most damage=-- most shots=-- most under fire=-- moved furthest=--");
}
