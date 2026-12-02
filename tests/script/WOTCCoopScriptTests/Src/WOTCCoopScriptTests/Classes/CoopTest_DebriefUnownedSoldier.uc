// A guest's mission summary gives a soldier with no owner to the host. The host plays such a soldier in the mission
// (a recruit staffed on a covert action reaches a Chosen ambush squad untagged, CoopSquadRules), so the summary's
// player is the host's, not slot -1 ("Player 0" in player 4's colour). A guest's soldier keeps its player. Runs with
// the game's templates (CoopTemplateTests).
// Break: CoopDebrief.SoldierOf copies the owner as it is (the unowned soldier reads -1).
class CoopTest_DebriefUnownedSoldier extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Ann, Zed;
	local int StrategyStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_BattleData');
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Ann = AddSoldier(Frame, 1, "Ann");
	Zed = AddSoldier(Frame, class'CoopOwnership'.const.NO_OWNER, "Zed");
	XComHQ.Squad.AddItem(Ann.GetReference());
	XComHQ.Squad.AddItem(Zed.GetReference());
	Frame.CreateNewStateObject(class'XComGameState_BattleData');
	Submit(Frame);
	StrategyStart = LastFrame();
	ExpectInt("the soldier's owner in the campaign", class'CoopOwnership'.static.OwnerOf(Zed), class'CoopOwnership'.const.NO_OWNER);

	class'CoopDebrief'.static.ReadFrom(StrategyStart);
	ExpectInt("the owner of a soldier with none", DebriefSoldier("Zed").Owner, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	ExpectInt("the owner of a guest's soldier", DebriefSoldier("Ann").Owner, 1);
}
