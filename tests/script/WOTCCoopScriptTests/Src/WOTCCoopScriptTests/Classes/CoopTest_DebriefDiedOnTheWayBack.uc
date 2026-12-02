// The way back from a mission kills a soldier still bleeding out (the squad left an objective open) and a captured
// soldier whose template dies when captured (the SPARK), after the return's strategy start
// (XComGameStateContext_StrategyGameRule.SquadTacticalToStrategyTransfer). The game counts both dead (DeadCrew), so
// the guest's mission summary lists them KIA, and a captured soldier of another template CAPTURED. Runs with the
// game's templates (CoopTemplateTests).
// Break: CoopDebrief.ReadFrom reads each soldier at the strategy start (the soldier bleeding out reads wounded), or
// CoopDebrief.SoldierOf reads a captured soldier as CAPTURED before it checks for death, as the after-action report
// does.
class CoopTest_DebriefDiedOnTheWayBack extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Ann, Bo, Cy;
	local int MissionStart, StrategyStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Bo = AddSoldier(Frame, 1, "Bo");
	Cy = AddSoldier(Frame, 1, "Cy");
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Bo.GetReference());
	XComHQ.Squad.AddItem(Cy.GetReference());
	Submit(Frame);
	MissionStart = LastFrame();

	// bleeding out keeps 1 HP (X2StatusEffects.BleedingOutEffectAdded)
	Frame = NewFrame();
	Ann = ChangeUnit(Frame, Ann);
	Ann.bBleedingOut = true;
	Ann.SetCurrentStat(eStat_HP, 1);
	ChangeUnit(Frame, Bo).bCaptured = true;
	ChangeUnit(Frame, Cy).bCaptured = true;
	Submit(Frame);
	StrategyStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SetCurrentStat(eStat_HP, 0);
	ChangeUnit(Frame, Bo).SetCurrentStat(eStat_HP, 0);
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(StrategyStart, MissionStart);
	ExpectStr("the summary's soldiers", DebriefRows(), "Rk. Ann Lee 1 KIA / Rk. Bo Lee 1 KIA / Rk. Cy Lee 1 CAPTURED");
}
