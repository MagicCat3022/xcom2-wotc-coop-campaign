// The game of a script test in a mission (CoopTest_SharedRejoinGetsNoSwitch): its ruleset is the one the test gives it
// (UseRules), so CoopSession.InTactical and CoopTactical.SharedTurns see a mission.
class CoopTestMissionGame extends CoopTestGame;

function UseRules(X2GameRuleset Rules)
{
	GameRuleset = Rules;
}
