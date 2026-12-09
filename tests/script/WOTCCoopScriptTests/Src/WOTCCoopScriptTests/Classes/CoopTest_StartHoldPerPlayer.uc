// The first turn of a map the host built waits for the guests on their way with per-player turns as with shared turns
// (Q167); a loaded game's first turn does not wait, since the base begins it in its load path.
// Break: CoopTacticalRuleset.StartHoldKind holds the first turn only with shared turns, or holds a loaded game's.
class CoopTest_StartHoldPerPlayer extends CoopScriptTest;

function Run()
{
	local array<int> Owners;

	ExpectInt("what a per-player map's first turn waits for", class'CoopTacticalRuleset'.static.StartHoldKind(true, false, false, Owners),
		class'CoopTacticalRuleset'.const.HOLD_FIRST_TURN);
	ExpectInt("what a loaded game's first turn waits for", class'CoopTacticalRuleset'.static.StartHoldKind(true, true, false, Owners),
		class'CoopTacticalRuleset'.const.HOLD_NONE);
}
