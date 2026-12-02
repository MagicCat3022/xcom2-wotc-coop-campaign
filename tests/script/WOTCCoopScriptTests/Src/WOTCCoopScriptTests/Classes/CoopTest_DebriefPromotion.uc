// A guest's mission summary names each soldier's promotion from the mission. The game gives the mission's XP and
// clears the flag of a soldier's last promotion (bRankedUp) before the return's strategy start
// (XComGameState_XpManager), so a rookie with its first kill can rank up: "Promoted to Squaddie". The host can promote
// a soldier on its after-action report before it sends the campaign: a Squaddie promoted there reads "Promoted to
// Corporal". A rookie with no kill reads no promotion. Runs with the game's templates (rank names,
// CoopTemplateTests).
// Break: CoopDebrief.SoldierOf drops the rule for a soldier the host promoted (its rank above the mission start's), or
// names the current rank of a soldier that can rank up.
class CoopTest_DebriefPromotion extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Ann, Bo, Cy, Alien;
	local int MissionStart, StrategyStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Bo = AddSoldier(Frame, 1, "Bo");
	Bo.RankUpSoldier(Frame, 'Ranger');
	Cy = AddSoldier(Frame, 1, "Cy");
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Bo.GetReference());
	XComHQ.Squad.AddItem(Cy.GetReference());
	Submit(Frame);
	MissionStart = LastFrame();

	Frame = NewFrame();
	Ann = ChangeUnit(Frame, Ann);
	Ann.SimGetKill(Alien.GetReference());
	Ann.KillCount = 1;
	ChangeUnit(Frame, Bo).bRankedUp = false;
	Submit(Frame);
	StrategyStart = LastFrame();

	Frame = NewFrame();
	ChangeUnit(Frame, Bo).RankUpSoldier(Frame);
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(StrategyStart, MissionStart);
	ExpectStr("the rookie's promotion", DebriefSoldier("Ann").Promotion, "Promoted to Squaddie");
	ExpectStr("the promotion the host gave", DebriefSoldier("Bo").Promotion, "Promoted to Corporal");
	ExpectStr("the promotion of a rookie with no kill", DebriefSoldier("Cy").Promotion, "");
}
