// The host sends a mission's result with its return to the Avenger (CoopMissionReport), and the guest's return screen
// names it under its title: a lost mission reads "Mission failed".
// Break: CoopMissionReport.ResultOf reads a lost mission as a success, or Receive drops the result.
class CoopTest_ReturnScreenResult extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_BattleData BattleData;
	local CoopMissionReport.CoopMissionNumbers Numbers;

	Frame = NewFrame();
	BattleData = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	BattleData.bLocalPlayerWon = false;
	Submit(Frame);
	class'CoopMissionReport'.default.Result = 0;
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(
		class'CoopMissionReport'.static.ResultOf(BattleData), BattleData.ObjectID, Numbers));
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bReturn = true;
	class'CoopMissionLoading'.default.MissionName = "";
	ExpectStr("the return screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Mission failed");
}
