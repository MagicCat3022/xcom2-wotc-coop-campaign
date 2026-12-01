// A guest soldier promoted since its last mission (armory, class training, a reward soldier's rank) still carries
// bRankedUp at the mission's end: CleanupTacticalMission clears it only after the return report, and the after-action
// then promotes the soldier by its kills. The return report says so: "promoted to Squaddie". Runs with the game's
// templates (rank names, CoopTemplateTests).
// Break: CoopMissionReport.SoldierNews asks XComGameState_Unit.CanRankUpSoldier, which is false while bRankedUp is set.
class CoopTest_ReturnReportRankedUp extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local XComGameState_Unit Unit;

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
	Unit = class'CoopTest_ReturnReportOwnSoldiers'.static.AddSoldier(Frame, 1, "Ann", 1, 5);
	Unit.bRankedUp = true;
	XComHQ.Squad.AddItem(Unit.GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Battle.bLocalPlayerWon = true;
	Submit(Frame);

	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.Build());
	ExpectStr("the soldier's line", class'CoopMissionReport'.default.Lines[0], "Rk. Ann Lee: promoted to Squaddie");
}
