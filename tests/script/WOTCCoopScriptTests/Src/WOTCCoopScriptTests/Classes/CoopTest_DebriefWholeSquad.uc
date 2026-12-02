// A guest's mission summary lists the squad the host's after-action report lists: XComHQ's squad at the return's
// strategy start, each soldier with its player and status, and leaves out the soldiers the mission provided. The
// squad: the guest's soldier killed in the mission, its captured soldier, the host's untouched soldier and a VIP the
// mission provided. After the strategy start, the way back takes the VIP out of the squad and the host's Continue on
// the after-action report takes out the dead and the captured. The mission is lost. Runs with the game's templates
// (CoopTemplateTests).
// Break: CoopDebrief.ReadFrom lists the current XComHQ.Squad (the dead and the captured are missing), or lists the
// mission-provided VIP.
class CoopTest_DebriefWholeSquad extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local XComGameState_Unit Ann, Bo, Cy, Vip;
	local int MissionStart, StrategyStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_BattleData');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Bo = AddSoldier(Frame, 1, "Bo");
	Cy = AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Cy");
	Vip = AddSoldier(Frame, class'CoopOwnership'.const.NO_OWNER, "Vip");
	Vip.bMissionProvided = true;
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Bo.GetReference());
	XComHQ.Squad.AddItem(Cy.GetReference());
	XComHQ.Squad.AddItem(Vip.GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Battle.m_strOpName = "Operation Test";
	Battle.bLocalPlayerWon = false;
	Submit(Frame);
	MissionStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SetCurrentStat(eStat_HP, 0);
	ChangeUnit(Frame, Bo).bCaptured = true;
	Submit(Frame);
	StrategyStart = LastFrame();

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.Squad.Length = 0;
	XComHQ.Squad.AddItem(Cy.GetReference());
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(StrategyStart, MissionStart);
	ExpectStr("the summary's soldiers", DebriefRows(), "Rk. Ann Lee 1 KIA / Rk. Bo Lee 1 CAPTURED / Rk. Cy Lee 0 ACTIVE");
	ExpectText("the summary's mission line", class'CoopDebriefScreen'.static.MissionLine(), "Operation Test: ");
	ExpectText("the summary's mission line", class'CoopDebriefScreen'.static.MissionLine(), "Mission failed");
}
