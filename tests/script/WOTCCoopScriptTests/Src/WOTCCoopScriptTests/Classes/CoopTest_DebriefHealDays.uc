// A guest's mission summary gives a wounded soldier's days to heal as the after-action report does: the hours left on
// its heal project, in whole days rounded up. The project is paused, so the hours are the after-action report's
// estimate at the Avenger's heal rate: 4900 points at 100 per hour, 49 hours, 3 days. A project that makes progress
// needs the strategy layer's clock (STRATEGYRULES), which a template test has not. Runs with the game's templates
// (CoopTemplateTests).
// Break: CoopDebrief.HealDays rounds the hours down (2 days).
class CoopTest_DebriefHealDays extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersProjectHealSoldier Heal;
	local XComGameState_Unit Ann;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_HeadquartersProjectHealSoldier');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	XComHQ.HealingRate = 100;
	Ann = AddSoldier(Frame, 1, "Ann");
	Ann.SetCurrentStat(eStat_HP, 3);
	XComHQ.Squad.AddItem(Ann.GetReference());
	Heal = XComGameState_HeadquartersProjectHealSoldier(Frame.CreateNewStateObject(class'XComGameState_HeadquartersProjectHealSoldier'));
	Heal.ProjectFocus = Ann.GetReference();
	Heal.ProjectPointsRemaining = 4900;
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(LastFrame(), -1);
	ExpectInt("the days to heal", DebriefSoldier("Ann").Days, 3);
}
