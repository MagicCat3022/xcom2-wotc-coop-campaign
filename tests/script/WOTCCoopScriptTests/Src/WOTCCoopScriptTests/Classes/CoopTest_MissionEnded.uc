// A mission has ended on this map once the history holds the game's end frame after the map's start state, also
// with frames after it (CoopHarness.MissionEnded, where @passturns stops for the end screens that follow on the same
// map).
// Break: MissionEnded takes a turn's end for the mission's end, or reads only the latest frame.
class CoopTest_MissionEnded extends CoopScriptTest;

function Run()
{
	StartMap();
	RuleFrame(eGameRule_PlayerTurnBegin);
	RuleFrame(eGameRule_PlayerTurnEnd);
	RuleFrame(eGameRule_PlayerTurnBegin);
	Expect(!class'CoopHarness'.static.MissionEnded(), "the mission had ended in its second turn");
	RuleFrame(eGameRule_TacticalGameEnd);
	RuleFrame(eGameRule_PlayerTurnEnd);
	Expect(class'CoopHarness'.static.MissionEnded(), "the mission had not ended after its end frame");
}

// a mission map's start state (XComPlayerController.TransferToNewMission builds one with its own context)
static function StartMap()
{
	local XComGameStateContext_TacticalGameRule Context;

	Context = XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext());
	Context.GameRuleType = eGameRule_TacticalGameStart;
	Submit(`XCOMHISTORY.CreateNewGameState(false, Context));
}

static function RuleFrame(GameRuleStateChange Rule)
{
	local XComGameStateContext_TacticalGameRule Context;

	Context = XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext());
	Context.GameRuleType = Rule;
	Submit(`XCOMHISTORY.CreateNewGameState(true, Context));
}
