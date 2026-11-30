// A player without the baton keeps its frames that only change existing objects: of those, CoopStrategyRuleset drops
// the breakthrough tech pick alone (DropsBreakthroughRoll). "Sitrep Intro alert seen" is such a frame
// (XComHQPresentationLayer).
// Break: DropsBreakthroughRoll drops every frame of a player without the baton.
class CoopTest_BreakthroughOtherFrameKept extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Sitrep Intro alert seen"));
	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bApplyingRemote = false;
	Expect(!class'CoopStrategyRuleset'.static.DropsBreakthroughRoll(Pending, true), "a player without the baton dropped the alert frame");
}
