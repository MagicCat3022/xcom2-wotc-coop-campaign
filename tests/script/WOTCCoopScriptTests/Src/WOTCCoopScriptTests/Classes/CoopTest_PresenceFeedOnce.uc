// The feed sends one entry per ability a player uses. An ability that reactions can interrupt fires 'AbilityActivated'
// at its interrupt step and again at its resume or full state; the feed counts only the second, as the game's own
// listeners do (CoopPresence.CountsAsUse). Each shot went out twice, and the other player saw two notices (run
// 20261207-180704-test_shared_turn: two "feed sent:" at 76.44 s on A, two "notice shown:" at 75.90 s on B).
// Break: CountsAsUse counts the interrupt step, or leaves out the resume or an ability that cannot be interrupted.
class CoopTest_PresenceFeedOnce extends CoopScriptTest;

function Run()
{
	local XComGameStateContext_Ability Context;

	Context = new class'XComGameStateContext_Ability';
	Context.SetInterruptionStatus(eInterruptionStatus_Interrupt);
	Expect(!class'CoopPresence'.static.CountsAsUse(Context), "the interrupt step of an ability counts as its use");
	Context.SetInterruptionStatus(eInterruptionStatus_Resume);
	Expect(class'CoopPresence'.static.CountsAsUse(Context), "the resume of an interrupted ability does not count as its use");
	Context.SetInterruptionStatus(eInterruptionStatus_None);
	Expect(class'CoopPresence'.static.CountsAsUse(Context), "an ability that was not interrupted does not count as its use");
}
