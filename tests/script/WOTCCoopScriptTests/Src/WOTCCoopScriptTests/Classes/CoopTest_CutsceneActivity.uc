// A player who watches a story movie is "Watching a cutscene" in the player list, not the activity of the screen that
// was on top before the movie (the post-mission loot screen is a UIInventory: "Looking at the inventory"). Other phases
// say nothing of their own: the screens do. The movie blocks the player's game, which then sends no news: the text stays
// while the partner's phase is the movie, and goes stale as any other text when it is not.
// Break: CoopActivity.PhaseText answers for another phase or for none, or gives another text; CoopActivity.TextOf drops
// the text of a partner in a movie after 30 s, or keeps it after the movie.
class CoopTest_CutsceneActivity extends CoopScriptTest;

function Run()
{
	ExpectStr("the cutscene phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_CUTSCENE), "Watching a cutscene");
	ExpectStr("no phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_NONE), "");
	ExpectStr("the loading phase", class'CoopActivity'.static.PhaseText(class'CoopHeartbeat'.const.PHASE_LOADING), "");
	TextInAMovie();
}

function TextInAMovie()
{
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 43200;
	class'CoopActivity'.default.SlotText.Length = 4;
	class'CoopActivity'.default.SlotAt.Length = 4;
	class'CoopActivity'.default.SlotText[1] = "Watching a cutscene";
	class'CoopActivity'.default.SlotAt[1] = 43200 - 100;    // news 100 s ago
	class'CoopHeartbeat'.default.Slots.Length = 0;
	class'CoopHeartbeat'.default.Slots.AddItem(1);
	class'CoopHeartbeat'.default.HeardAt.Length = 0;
	class'CoopHeartbeat'.default.HeardAt.AddItem(43200 - 100);
	class'CoopHeartbeat'.default.Phases.Length = 0;
	class'CoopHeartbeat'.default.Phases.AddItem(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopHeartbeat'.default.PhaseAt.Length = 0;
	class'CoopHeartbeat'.default.PhaseAt.AddItem(43200 - 100);
	class'CoopHeartbeat'.default.CutsceneSeconds = 240;
	ExpectStr("100 s into the movie", class'CoopActivity'.static.TextOf(1), "Watching a cutscene");
	class'CoopHeartbeat'.default.Phases[0] = class'CoopHeartbeat'.const.PHASE_NONE;
	ExpectStr("the movie is over, the news is old", class'CoopActivity'.static.TextOf(1), "");
	class'CoopHeartbeat'.default.Phases[0] = class'CoopHeartbeat'.const.PHASE_CUTSCENE;
	class'CoopHeartbeat'.default.PhaseAt[0] = 43200 - 300;    // past the movie's bound
	ExpectStr("past the movie's bound", class'CoopActivity'.static.TextOf(1), "");
	class'CoopActivity'.default.SlotText[1] = "Looking at the inventory";
	class'CoopHeartbeat'.default.PhaseAt[0] = 43200 - 100;
	ExpectStr("another text goes stale in a movie", class'CoopActivity'.static.TextOf(1), "");
	class'CoopActivity'.default.SlotText[1] = "";
	class'CoopHeartbeat'.default.Slots.Length = 0;
	class'CoopHeartbeat'.default.HeardAt.Length = 0;
	class'CoopHeartbeat'.default.Phases.Length = 0;
	class'CoopHeartbeat'.default.PhaseAt.Length = 0;
	class'CoopMissionLoading'.default.bTestClock = false;
}
