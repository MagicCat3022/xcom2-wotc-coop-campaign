//---------------------------------------------------------------------------------------
//  FILE:    CoopHangAction.uc
//  PURPOSE: Test only (@hangvis, CoopTestContext): a visualization action that never ends by itself. With red screens
//           on it runs past its time-out as a hung action does ("detected a time out, which will likely result in a
//           hang") and holds the visualizer until something finishes it (CoopTacticalRuleset.FinishTimedOutActions);
//           with red screens off (-noRedScreens) the engine ends it at its time-out (CoopTacticalRuleset.OnActionCompleted).
//           With a CameraUnit it first puts a camera on that unit on the camera stack, as X2Action_NoiseIndicator (the
//           hidden-movement indicator) does: an X2Camera_LookAtActor of the class's priority, eCameraPriority_GameActions,
//           with no end of its own, which only HandleNewUnitSelection takes off once the action hangs.
//---------------------------------------------------------------------------------------
class CoopHangAction extends X2Action;

var int CameraUnit;                     // the ObjectID of the unit the camera looks at; 0: no camera
var X2Camera_LookAtActor HangCamera;

simulated state Executing
{
Begin:
	`log("hang action runs on frame" @ CurrentHistoryIndex,, 'CoopShared');
	if (CameraUnit > 0)
	{
		HangCamera = new class'X2Camera_LookAtActor';
		HangCamera.ActorToFollow = `XCOMHISTORY.GetVisualizer(CameraUnit);
		`CAMERASTACK.AddCamera(HangCamera);
		`log("hang action holds a camera on unit" @ CameraUnit @ "priority=" $ int(HangCamera.Priority),, 'CoopShared');
	}
	while (true)
	{
		Sleep(0.5);
	}
}

event HandleNewUnitSelection()
{
	if (HangCamera != none)
	{
		`CAMERASTACK.RemoveCamera(HangCamera);
		HangCamera = none;
		`log("hang action took its camera off the stack",, 'CoopShared');
	}
}
