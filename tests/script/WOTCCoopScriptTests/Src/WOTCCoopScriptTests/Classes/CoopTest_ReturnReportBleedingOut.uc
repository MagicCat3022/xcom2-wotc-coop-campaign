// A guest soldier still bleeding out at the mission's end dies on the way back unless the squad completed every
// tactical objective (the game recovers the squad then). The return report says so: "killed" with an objective left
// open, "wounded" with all of them complete. Runs with the game's templates (CoopTemplateTests).
// Break: CoopMissionReport.SoldierNews reads a soldier bleeding out as wounded, or ignores the completed objectives.
class CoopTest_ReturnReportBleedingOut extends CoopScriptTest;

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
	// bleeding out keeps 1 HP (X2StatusEffects.BleedingOutEffectAdded)
	Unit = class'CoopTest_ReturnReportOwnSoldiers'.static.AddSoldier(Frame, 1, "Ann", 0, 1);
	Unit.bBleedingOut = true;
	XComHQ.Squad.AddItem(Unit.GetReference());
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Battle.bLocalPlayerWon = true;
	Battle.MapData.ActiveMission.MissionObjectives.Add(1);
	Battle.MapData.ActiveMission.MissionObjectives[0].bIsTacticalObjective = true;
	Submit(Frame);

	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.Build());
	ExpectStr("an objective left open", class'CoopMissionReport'.default.Lines[0], "Rk. Ann Lee: killed");

	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	class'CoopLink'.default.GuestHost = "";
	Frame = NewFrame();
	Battle = XComGameState_BattleData(Frame.ModifyStateObject(class'XComGameState_BattleData', Battle.ObjectID));
	Battle.MapData.ActiveMission.MissionObjectives[0].bCompleted = true;
	Submit(Frame);
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.Build());
	ExpectStr("every objective complete", class'CoopMissionReport'.default.Lines[0], "Rk. Ann Lee: wounded");
}
