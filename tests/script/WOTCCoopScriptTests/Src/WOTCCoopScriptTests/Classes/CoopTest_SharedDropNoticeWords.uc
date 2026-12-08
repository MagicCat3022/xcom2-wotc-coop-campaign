// A kept order the rules drop says why in the game's own words where the game has them: why the soldier cannot use the
// ability now first, then that the ability is not available for its target, else that the situation changed.
// Break: CoopSharedTurn.DropNotice shows other words than the game's (XComGame.int), puts the target before the soldier's
// state, or shows the game's "Unknown error".
class CoopTest_SharedDropNoticeWords extends CoopScriptTest;

function Run()
{
	ExpectStr("no action points left", class'CoopSharedTurn'.static.DropNotice('AA_CannotAfford_ActionPoints', true),
		"Not enough action points.");
	ExpectStr("the target changed", class'CoopSharedTurn'.static.DropNotice('AA_Success', true),
		"This ability is not available for this target.");
	ExpectStr("something else changed", class'CoopSharedTurn'.static.DropNotice('AA_Success', false),
		"The situation changed. Give the order again.");
	ExpectStr("the ability is gone", class'CoopSharedTurn'.static.DropNotice('', false),
		"The situation changed. Give the order again.");
	ExpectStr("an unknown error", class'CoopSharedTurn'.static.DropNotice('AA_UnknownError', false),
		"The situation changed. Give the order again.");
}
