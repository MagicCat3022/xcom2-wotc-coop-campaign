// Shared turns: at a decision point of the squad on a machine that plays the turn, the soldier that stayed selected
// from watching gets the active-unit input back (CoopTacticalController.GiveInputBack) when the watch left the input
// off (Multiplayer_Inactive); any other input stays as it is, with no soldier selected the game's own selection gives
// it, and the aliens' decisions give none.
// Break: the rule gives nothing: the player has no cursor, no path and no move after the other player's action (live game
// 2026-12-06); it gives the input again in ActiveUnit_Moving: the player's waypoints go at each decision point; it gives
// it during targeting or a cinematic, with no soldier selected, or in the aliens' turn.
class CoopTest_SharedInputGivenBack extends CoopScriptTest;

function Run()
{
	Expect(class'CoopTacticalController'.static.InputNeedsGivingBack('Multiplayer_Inactive', true, true),
		"watch left the input off, soldier selected: given back");
	Expect(!class'CoopTacticalController'.static.InputNeedsGivingBack('Multiplayer_Inactive', false, true),
		"watch left the input off, no soldier selected: the game's selection gives it");
	Expect(!class'CoopTacticalController'.static.InputNeedsGivingBack('Multiplayer_Inactive', true, false),
		"aliens' decision: no input");
	Expect(!class'CoopTacticalController'.static.InputNeedsGivingBack('ActiveUnit_Moving', true, true),
		"active-unit input already: left, so the waypoints stay");
	Expect(!class'CoopTacticalController'.static.InputNeedsGivingBack('Cinematic', true, true), "cinematic: left");
	Expect(!class'CoopTacticalController'.static.InputNeedsGivingBack('InTransition', true, true), "transition: left");
}
