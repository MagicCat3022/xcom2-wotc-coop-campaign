// A captured guest soldier whose template dies when captured (the SPARK) dies on the way back
// (XComGameStateContext_StrategyGameRule.SquadTacticalToStrategyTransfer). The return report says "killed" for it and
// "captured" for a captured soldier of another template. The mission is lost. Runs with the game's templates
// (CoopTemplateTests).
// Break: CoopMissionReport.SoldierNews reads every captured soldier as captured.
class CoopTest_ReturnReportDiesWhenCaptured extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BattleData Battle;
	local XComGameState_Unit Unit;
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
	Unit = class'CoopTest_ReturnReportOwnSoldiers'.static.AddSoldier(Frame, 1, "Ann", 0, 5);
	Unit.bCaptured = true;
	Unit.GetMyTemplate().bDiesWhenCaptured = true;
	XComHQ.Squad.AddItem(Unit.GetReference());
	Unit = class'CoopTest_ReturnReportOwnSoldiers'.static.AddSoldier(Frame, 1, "Bo", 0, 5);
	Unit.bCaptured = true;
	XComHQ.Squad.AddItem(Unit.GetReference());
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
	ExpectStr("the guest's lines", Lines, "Rk. Ann Lee: killed / Rk. Bo Lee: captured");
}
