//---------------------------------------------------------------------------------------
//  FILE:    CoopHangAction.uc
//  PURPOSE: Test only (@hangvis, CoopTestContext): a visualization action that never ends by itself. It runs past its
//           time-out as a hung action does ("detected a time out, which will likely result in a hang") and holds the
//           visualizer until something finishes it (XComGameStateVisualizationMgr.DebugClearHangs).
//---------------------------------------------------------------------------------------
class CoopHangAction extends X2Action;

simulated state Executing
{
Begin:
	`log("hang action runs on frame" @ CurrentHistoryIndex,, 'CoopShared');
	while (true)
	{
		Sleep(0.5);
	}
}
