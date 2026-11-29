//---------------------------------------------------------------------------------------
//  FILE:    CoopAction_PlayMatinee.uc
//  PURPOSE: Replaces X2Action_PlayMatinee (ModClassOverrides), in co-op and in single player. The base action
//           makes its matinee camera in PlayMatinee only for a matinee with a base actor
//           (SeqAct_PlayGameStateMatinee.MatineeBaseActorTag) while no new unit is selected, and its Tick advances
//           the matinee (UpdateMatinee) only while that camera exists. UpdateMatinee empties Matinees when the
//           playback ends, and Executing waits for that, so a matinee without the camera never ends and the action
//           holds the visualizer: the turn never starts.
//           A kismet game state names its sequence op by the op's name and outermost package
//           (XComGameStateContext_Kismet.SeqOpName, SeqOpMap). Every parcel level streams into the plot's package,
//           so ops of the same name in two parcels resolve to the first one found. The psionic transmitter's start
//           (BP_PsionicTransmitter's SeqAct_PlayGameStateMatinee_0, with a base) can resolve to the op of that name
//           in the Slums parcel md_Propaganda_Park_01: the test shot "statuecam", with no base.
//           This action stops a matinee that gets no camera at once: no camera would show it. A matinee with the
//           camera plays as in the base game. The subclasses of X2Action_PlayMatinee (the drop-ship intro, AI
//           reveals) keep the base game's class.
//---------------------------------------------------------------------------------------
class CoopAction_PlayMatinee extends X2Action_PlayMatinee;

simulated state Executing
{
Begin:
	PlayMatinee();

	// PlayMatinee's condition for the camera
	if (bNewUnitSelected || MatineeBases.Length == 0)
	{
		StopWithoutCamera();
	}

	while (Matinees.Length > 0)
	{
		Sleep(0.0f);
	}

	CompleteAction();
}

// state code cannot declare locals
function StopWithoutCamera()
{
	local SeqAct_Interp Matinee;

	foreach Matinees(Matinee)
	{
		`log("matinee" @ (Matinee != none ? Matinee.ObjComment : "none") @ "has no camera: stopped without playing",, 'CoopTactical');
		if (Matinee != none)
		{
			Matinee.Stop();
		}
	}
	Matinees.Length = 0;
}
