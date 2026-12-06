//---------------------------------------------------------------------------------------
//  FILE:    CoopAction_HideLoadingScreen.uc
//  PURPOSE: Replaces X2Action_HideLoadingScreen (ModClassOverrides). With a connection open the game is no single-player
//           one, so a mission's start-state visuals end with this action, which stops the loading movie
//           (XComGameStateContext_TacticalGameRule.ContextBuildVisualization). A guest that enters a mission as a
//           watcher then syncs every visualizer to the newest frame (CoopTacticalRuleset
//           LoadTacticalGame.SyncVisualizationMgr), and that sync takes about as long as the movie takes to stop
//           (0.3 s). The load's begin block keeps the map black for 4 s, which the loading screen covers and in which
//           the dead lie down, only when it still finds the movie playing after the sync: it no longer did, so the
//           map showed at once, black for a frame and with no loading screen, and the dead fell on camera 2 s after
//           the sync (runs 20261206-010112-test_mission, 20261206-004841-test_deadbodies_rejoin). For such a guest's
//           load this action leaves the movie to the begin block, as a save load does (its start state has no such
//           action). Everywhere else it plays as in the base game.
//---------------------------------------------------------------------------------------
class CoopAction_HideLoadingScreen extends X2Action_HideLoadingScreen;

function HideLoadingScreen()
{
	if (class'CoopTactical'.default.bEnterMissionWatching && `TACTICALRULES.bProcessingLoad)
	{
		`log("joining: the loading movie stays up until the load's end",, 'CoopHandoff');
		return;
	}
	super.HideLoadingScreen();
}
