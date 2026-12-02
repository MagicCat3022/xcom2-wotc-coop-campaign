//---------------------------------------------------------------------------------------
//  FILE:    CoopTestContext.uc
//  PURPOSE: Test only: the frames of harness steps that need their own visualization on every machine. A context
//           reaches the other machines with its class and its values, and each machine builds its visualization:
//           - HangSlot (@hangvis, CoopSharedSteps): player HangSlot's machine shows the frame with a CoopHangAction,
//             a visualization that never ends by itself;
//           - bSyncUnits (@dropunit ... seen, CoopContentTests): the units of the frame move their models to their tile.
//---------------------------------------------------------------------------------------
class CoopTestContext extends XComGameStateContext_ChangeContainer;

var int HangSlot;
var bool bSyncUnits;

protected function ContextBuildVisualization()
{
	local VisualizationActionMetadata Metadata, Empty;
	local XComGameState_BaseObject StateObject;
	local XComGameState_Unit Unit;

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
		class'CoopHangAction'.static.AddToVisualizationTree(Metadata, self);
		`log("hang visualization built for frame" @ AssociatedState.HistoryIndex,, 'CoopShared');
	}
}

defaultproperties
{
	HangSlot=-1
}
