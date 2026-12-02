// A guest's mission summary counts a soldier's kills in the mission: its kills since the mission's start. The soldier
// had 2 kills before the mission and 2 in it. Runs with the game's templates (CoopTemplateTests).
// Break: CoopDebrief.SoldierOf gives the soldier's career kills as its kills in the mission (4).
class CoopTest_DebriefMissionKills extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Ann, Alien;
	local int MissionStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Ann.SimGetKill(Alien.GetReference());
	Ann.SimGetKill(Alien.GetReference());
	XComHQ.Squad.AddItem(Ann.GetReference());
	Submit(Frame);
	MissionStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SimGetKill(Alien.GetReference());
	Submit(Frame);
	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SimGetKill(Alien.GetReference());
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(LastFrame(), MissionStart);
	ExpectInt("the soldier's career kills", DebriefSoldier("Ann").Kills, 4);
	ExpectInt("the soldier's kills in the mission", DebriefSoldier("Ann").MissionKills, 2);
}
