//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionReport.uc
//  PURPOSE: The mission's result for a guest's return screen. The host's game runs the mission summary and the
//           after-action report alone (CoopLink.HostCloseForReturn closes the connection first), and a guest goes from
//           the mission map straight to its return screen. So the host sends the result with "CoopMissionReturning",
//           and the return screen names it (CoopMissionLoading). The whole squad's summary waits for the host's
//           campaign on the Avenger (CoopDebrief). A plain Object; the guest's result lives in class defaults (they
//           survive the map changes).
//---------------------------------------------------------------------------------------
class CoopMissionReport extends Object config(CoopCampaign);

const RESULT_SUCCESS = 1;
const RESULT_FAILED = 2;
const RESULT_ABORTED = 3;

var config int Result;              // guest: the last mission's result (RESULT_*; 0 = the host sent none)

// Host, at the mission's end (CoopLink.HostCloseForReturn, right before its close): the guests' return screen, with the
// result.
static function SendReturning()
{
	local array<byte> Params;

	Params = Build();
	`XCOMNETMANAGER.SendRemoteCommand("CoopMissionReturning", Params);
}

// "CoopMissionReturning"'s parameters: the result.
static function array<byte> Build()
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ResultOf(XComGameState_BattleData(
		`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'))), Params);
	return Params;
}

// The result (RESULT_*) a mission's battle data holds
static function int ResultOf(XComGameState_BattleData BattleData)
{
	if (BattleData.bMissionAborted)
	{
		return RESULT_ABORTED;
	}
	return BattleData.bLocalPlayerWon ? RESULT_SUCCESS : RESULT_FAILED;
}

// Guest, "CoopMissionReturning": the result.
static function Receive(array<byte> Params)
{
	default.Result = Params.Length == 0 ? 0 : class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	`log("mission report: result" @ ResultText(default.Result),, 'CoopReport');
}

// The return screen's line under its title, and the mission summary's (CoopDebrief)
static function string ResultText(int Of)
{
	switch (Of)
	{
	case RESULT_SUCCESS:
		return "Mission successful";
	case RESULT_FAILED:
		return "Mission failed";
	case RESULT_ABORTED:
		return "Mission aborted";
	}
	return "Mission over";
}
