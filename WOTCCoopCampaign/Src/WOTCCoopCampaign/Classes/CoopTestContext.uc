//---------------------------------------------------------------------------------------
//  FILE:    CoopTestContext.uc
//  PURPOSE: Test only: the frames of harness steps that need their own visualization on every machine. A context
//           reaches the other machines with its class and its values, and each machine builds its visualization:
//           - HangSlot (@hangvis, CoopSharedSteps): player HangSlot's machine shows the frame with a CoopHangAction,
//             a visualization that never ends by itself, with a camera on unit HangCameraUnit when it is set;
//           - LookSlot (@lookvis, CoopSharedSteps): player LookSlot's machine shows the frame with the look at unit
//             LookUnit that the hidden-movement indicator makes (X2Action_HiddenMovement.AddHiddenMovementActionToBlock):
//             an X2Action_CameraLookAt that ends once its camera has the unit on screen;
//           - bSyncUnits (@dropunit ... seen, CoopContentTests): the units of the frame move their models to their tile.
//---------------------------------------------------------------------------------------
class CoopTestContext extends XComGameStateContext_ChangeContainer;

var int HangSlot;
var int HangCameraUnit;
var int LookSlot;
var int LookUnit;
var bool bSyncUnits;

protected function ContextBuildVisualization()
{
	local VisualizationActionMetadata Metadata, Empty;
	local XComGameState_BaseObject StateObject;
	local XComGameState_Unit Unit;
	local CoopHangAction Hang;
	local X2Action_CameraLookAt Look;

	if (bSyncUnits)
	{
		foreach AssociatedState.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			Metadata = Empty;
			Metadata.StateObject_OldState = Unit;
			Metadata.StateObject_NewState = Unit;
			Metadata.VisualizeActor = Unit.GetVisualizer();
			class'X2Action_SyncVisualizer'.static.AddToVisualizationTree(Metadata, self);
		}
	}
	if (HangSlot >= 0 && HangSlot == class'CoopRole'.static.LocalSlot())
	{
		foreach AssociatedState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
		{
			break;
		}
		Metadata = Empty;
		Metadata.StateObject_OldState = StateObject;
		Metadata.StateObject_NewState = StateObject;
		Hang = CoopHangAction(class'CoopHangAction'.static.AddToVisualizationTree(Metadata, self));
		Hang.CameraUnit = HangCameraUnit;
		`log("hang visualization built for frame" @ AssociatedState.HistoryIndex,, 'CoopShared');
	}
	if (LookSlot >= 0 && LookSlot == class'CoopRole'.static.LocalSlot())
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(LookUnit));
		Metadata = Empty;
		Metadata.StateObject_OldState = Unit;
		Metadata.StateObject_NewState = Unit;
		Metadata.VisualizeActor = Unit.GetVisualizer();
		Look = X2Action_CameraLookAt(class'X2Action_CameraLookAt'.static.AddToVisualizationTree(Metadata, self));
		Look.LookAtActor = Metadata.VisualizeActor;
		Look.UseTether = false;
		Look.BlockUntilActorOnScreen = true;
		`log("look visualization built for frame" @ AssociatedState.HistoryIndex @ "on unit" @ LookUnit,, 'CoopShared');
	}
}

defaultproperties
{
	HangSlot=-1
	LookSlot=-1
}
