// A guest's loading screen loads on the mission map as soon as the map's UI is built, while the load still runs, and
// the load waits for it to be up before it stops its loading movie, at most 2 s: in the launch's last step, while the
// movie plays. Off a mission map the screen still waits for the presentation layer to be ready.
// Break: CoopMissionLoading.OverlayMayLoad waits for the load's end on a mission map (the screen then loads in the frame
// the game stops the movie, and the movie can end before it draws: run 20261207-131700-test_mission-hduwi0zl), or
// HoldsLoadingMovie holds with the screen up, past HOLD_SECONDS, without the movie or outside the last step.
class CoopTest_LoadingScreenBeforeMovieStops extends CoopScriptTest;

function Run()
{
	local bool bActive;
	local int Step;

	Expect(class'CoopMissionLoading'.static.OverlayMayLoad(true, true, false),
		"on a mission map the screen waits for the load's end, though the map's UI is built");
	Expect(!class'CoopMissionLoading'.static.OverlayMayLoad(true, false, false), "on a mission map the screen loads before its UI is built");
	Expect(!class'CoopMissionLoading'.static.OverlayMayLoad(false, true, false),
		"off a mission map the screen loads before the presentation layer is ready");
	Expect(class'CoopMissionLoading'.static.OverlayMayLoad(false, true, true), "off a mission map a ready presentation layer gets no screen");

	bActive = class'CoopMissionLoading'.default.bActive;
	Step = class'CoopMissionLoading'.default.Step;
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_LOADING;
	Expect(class'CoopMissionLoading'.static.HoldsLoadingMovie(true, false, 0.1), "the movie stops before the screen is up");
	Expect(class'CoopMissionLoading'.static.HoldsLoadingMovie(true, false, 1.9), "the wait ends before 2 s");
	Expect(!class'CoopMissionLoading'.static.HoldsLoadingMovie(true, true, 0.1), "the movie waits for a screen that is up");
	Expect(!class'CoopMissionLoading'.static.HoldsLoadingMovie(true, false, 2.0), "the movie waits past 2 s");
	Expect(!class'CoopMissionLoading'.static.HoldsLoadingMovie(false, false, 0.1), "the load waits without a loading movie");
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_JOINING;
	Expect(!class'CoopMissionLoading'.static.HoldsLoadingMovie(true, false, 0.1), "the load waits before the launch's last step");
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_LOADING;
	class'CoopMissionLoading'.default.bActive = false;
	Expect(!class'CoopMissionLoading'.static.HoldsLoadingMovie(true, false, 0.1), "the load waits with no loading screen");
	class'CoopMissionLoading'.default.bActive = bActive;
	class'CoopMissionLoading'.default.Step = Step;
}
