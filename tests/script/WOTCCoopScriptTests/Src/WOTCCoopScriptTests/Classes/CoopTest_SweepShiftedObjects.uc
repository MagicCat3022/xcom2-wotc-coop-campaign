// After a frame added an object to an earlier part of the fingerprint (a mission site), every objective sits one
// place further on than in the snapshot; the sweep (CoopSession.SweepInPlace) still compares each object with its
// own snapshot, finds the objective the game changed in place, and leaves the new object to its frame's batch.
// Break: SweepInPlace matches objects to the snapshot by position only.
class CoopTest_SweepShiftedObjects extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Objective Changed;

	Frame = NewFrame();
	AddObjective(Frame, eObjectiveState_InProgress);
	AddObjective(Frame, eObjectiveState_InProgress);
	Changed = AddObjective(Frame, eObjectiveState_NotStarted);
	Submit(Frame);
	ExpectInt("setup: the changed objective's ObjectID", Changed.ObjectID, 3);
	class'CoopSession'.default.SweepIDs.Length = 0;
	class'CoopSession'.default.SweepHashes.Length = 0;
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.static.SweepInPlace(true);

	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_MissionSite');
	Submit(Frame);
	Changed.ObjState = eObjectiveState_InProgress;
	class'CoopSession'.static.SweepInPlace();
	ExpectInts("the batch", class'CoopSession'.default.BatchObjects, Ints(3));
}
