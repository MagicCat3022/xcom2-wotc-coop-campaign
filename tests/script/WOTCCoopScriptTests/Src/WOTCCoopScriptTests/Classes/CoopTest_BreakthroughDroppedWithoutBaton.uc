// A connected player without the baton drops its own breakthrough tech pick: only the holder makes random strategy
// rolls (CoopStrategyRuleset.DropsBreakthroughRoll). XComGameState_HeadquartersXCom.GetAvailableTechsForResearch
// submits the pick as "Tech Tree Exhausted: Add Breakthrough".
// Break: DropsBreakthroughRoll does not name "Tech Tree Exhausted: Add Breakthrough".
class CoopTest_BreakthroughDroppedWithoutBaton extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Tech Tree Exhausted: Add Breakthrough"));
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bApplyingRemote = false;
	Expect(class'CoopStrategyRuleset'.static.DropsBreakthroughRoll(Pending, true), "a player without the baton kept its breakthrough pick");
}
