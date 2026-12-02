// A guest's mission summary shows each soldier's kills in the mission as the host counted them, sent with the
// result (CoopMissionReport): the history after the return holds nothing of the mission's start. Ann has 4 career
// kills, 1 of them in the mission. Bo has 2 career kills and no line in the host's report: its kills cell shows "-",
// never a number. A report of another mission (a guest that missed the last one) gives no soldier a count. Runs with
// the game's templates (CoopTemplateTests).
// Break: CoopDebrief.SoldierOf falls back to the career kills (Bo reads 2), or CoopMissionReport.MissionKillsFor reads
// a report of another mission (Ann reads 1 there).
class CoopTest_DebriefMissionKills extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local XComGameState_Unit Ann, Bo, Alien;
	local CoopMissionReport.CoopSoldierKills Row;
	local int i;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_BattleData');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Bo = AddSoldier(Frame, 1, "Bo");
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	for (i = 0; i < 4; i++)
	{
		Ann.SimGetKill(Alien.GetReference());
	}
	Bo.SimGetKill(Alien.GetReference());
	Bo.SimGetKill(Alien.GetReference());
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Bo.GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Submit(Frame);

	class'CoopMissionReport'.default.Mission = Battle.ObjectID;
	class'CoopMissionReport'.default.Kills.Length = 0;
	Row.UnitID = Ann.ObjectID;
	Row.Kills = 1;
	class'CoopMissionReport'.default.Kills.AddItem(Row);
	class'CoopDebrief'.static.ReadFrom(LastFrame());
	ExpectInt("the soldier's career kills", DebriefSoldier("Ann").Kills, 4);
	ExpectInt("the soldier's kills in the mission", DebriefSoldier("Ann").MissionKills, 1);
	ExpectStr("the kills cell of a soldier the host's report lacks", class'CoopDebriefScreen'.static.KillsText(DebriefSoldier("Bo")), "-");

	class'CoopMissionReport'.default.Mission = Battle.ObjectID + 1;
	class'CoopDebrief'.static.ReadFrom(LastFrame());
	ExpectStr("the kills cell from a report of another mission", class'CoopDebriefScreen'.static.KillsText(DebriefSoldier("Ann")), "-");
}
