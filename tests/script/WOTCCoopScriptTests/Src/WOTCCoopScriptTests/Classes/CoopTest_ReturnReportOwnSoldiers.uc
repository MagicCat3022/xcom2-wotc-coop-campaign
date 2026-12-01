// The host's return message carries the mission's result and one line per guest soldier with news (CoopMissionReport):
// killed, promoted (the kills for the next rank), wounded (health lost in the mission). Each guest keeps the lines of
// its own soldiers, and its return screen names the result. The squad: the guest's dead soldier, its soldier with a
// kill who lost health, its untouched soldier, and the host's wounded soldier. The mission is lost. Runs with the game's
// templates (rank names, CoopTemplateTests).
// Break: CoopMissionReport.SoldierNews leaves out the promotion or the wound, Receive keeps another player's lines, or a
// lost mission reads as a success.
class CoopTest_ReturnReportOwnSoldiers extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local string Lines;
	local int i;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_CoopCampaign');
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_BattleData');
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	XComHQ.Squad.Length = 0;
	XComHQ.Squad.AddItem(AddSoldier(Frame, 1, "Ann", 0, 0).GetReference());
	XComHQ.Squad.AddItem(AddSoldier(Frame, 1, "Bo", 1, 3).GetReference());
	XComHQ.Squad.AddItem(AddSoldier(Frame, 1, "Cy", 0, 5).GetReference());
	XComHQ.Squad.AddItem(AddSoldier(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST, "Di", 0, 2).GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Battle.bLocalPlayerWon = false;
	Submit(Frame);

	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.Build());
	for (i = 0; i < class'CoopMissionReport'.default.Lines.Length; i++)
	{
		Lines $= (i > 0 ? " / " : "") $ class'CoopMissionReport'.default.Lines[i];
	}
	ExpectStr("the guest's lines", Lines, "Rk. Ann Lee: killed / Rk. Bo Lee: promoted to Squaddie, wounded");
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bReturn = true;
	class'CoopMissionLoading'.default.MissionName = "";
	ExpectStr("the return screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Mission failed");
}

// A rookie of player Owner named "<First> Lee" with Kills kills and HP of 5 health left.
static function XComGameState_Unit AddSoldier(XComGameState Frame, int Owner, string First, int Kills, int HP)
{
	local X2CharacterTemplate Template;
	local XComGameState_Unit Unit;

	Template = new class'X2CharacterTemplate';
	Template.SetTemplateName('CoopTestSoldier');
	Template.bIsSoldier = true;
	Unit = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit', Template));
	class'CoopOwnership'.static.SetOwner(Unit, Owner);
	Unit.SetSoldierClassTemplate('Rookie');
	Unit.SetUnitName(First, "Lee", "");
	Unit.SetBaseMaxStat(eStat_HP, 5);
	Unit.SetCurrentStat(eStat_HP, HP);
	Unit.HighestHP = 5;
	Unit.LowestHP = HP;
	Unit.KillCount = Kills;
	return Unit;
}
