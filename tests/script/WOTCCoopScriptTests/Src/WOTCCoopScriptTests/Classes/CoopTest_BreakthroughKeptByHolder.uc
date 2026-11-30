// The baton holder's breakthrough tech pick goes into its history, and its merges carry it to the other players
// (CoopStrategyRuleset.DropsBreakthroughRoll).
// Break: DropsBreakthroughRoll drops the pick whether or not the player holds the baton.
class CoopTest_BreakthroughKeptByHolder extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Tech Tree Exhausted: Add Breakthrough"));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bApplyingRemote = false;
	Expect(!class'CoopStrategyRuleset'.static.DropsBreakthroughRoll(Pending, true), "the holder's breakthrough pick was dropped");
	class'CoopSession'.default.bHasBaton = false;
}
