// The host sends a mission's result with its return to the Avenger (CoopMissionReport), and the guest's return flight
// (CoopBriefingEnd) shows it as the game words it: a lost mission reads MISSION FAILED, a won one MISSION COMPLETE.
// Break: CoopMissionReport.ResultOf reads a lost mission as a success, Receive drops the result, or ResultLine words a
// result as another.
class CoopTest_ReturnScreenResult extends CoopScriptTest;

function Run()
{
	ExpectResult("a lost mission", false, class'UIMissionSummary'.default.m_strMissionFailed);
	ExpectResult("a won mission", true, class'UIMissionSummary'.default.m_strMissionComplete);
}

function ExpectResult(string What, bool bWon, string Words)
{
	local XComGameState Frame;
	local XComGameState_BattleData BattleData;
	local CoopMissionReport.CoopMissionNumbers Numbers;
	local CoopMissionReport.CoopMissionStats Stats;

	Frame = NewFrame();
	BattleData = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	BattleData.bLocalPlayerWon = bWon;
	Submit(Frame);
	class'CoopMissionReport'.default.Result = 0;
	class'CoopMissionReport'.static.Receive(class'CoopMissionReport'.static.BuildFrom(
		class'CoopMissionReport'.static.ResultOf(BattleData), BattleData.ObjectID, Numbers, "Operation Test", '', Stats));
	Expect(Words != "", What $ ": the game's words for the result are loaded");
	ExpectStr(What $ ": the return flight's result", class'CoopContentTests'.static.PlainText(
		class'CoopBriefingEnd'.static.ResultLine(class'CoopMissionReport'.default.Result)), Words);
}
