// A player who watches a story movie is "Watching a cutscene" in the player list, not the activity of the screen that
// was on top before the movie (the post-mission loot screen is a UIInventory: "Looking at the inventory"). Other phases
// say nothing of their own: the screens do.
// Break: CoopActivity.PhaseText answers for another phase or for none, or gives another text.
class CoopTest_CutsceneActivity extends CoopScriptTest;

function Run()
{
	ExpectStr("the cutscene phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_CUTSCENE), "Watching a cutscene");
	ExpectStr("no phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_NONE), "");
	ExpectStr("the loading phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_LOADING), "");
}
