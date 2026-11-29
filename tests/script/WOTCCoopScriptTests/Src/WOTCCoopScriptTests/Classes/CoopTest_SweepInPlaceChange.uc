// The holder's sweep (CoopSession.SweepInPlace) puts into the batch an object the game changed in place, outside
// any frame, and no other object. XComGameState_WorldRegion.AttemptMeetChosen completes an objective that way
// (commit 4218daa).
// Break: SweepInPlace skips the hash comparison, or compares an object's hash with another object's snapshot.
class CoopTest_SweepInPlaceChange extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Objective Located;

	Frame = NewFrame();
	AddObjective(Frame, eObjectiveState_InProgress);
	Located = AddObjective(Frame, eObjectiveState_InProgress);
	AddObjective(Frame, eObjectiveState_NotStarted);
	Submit(Frame);
	ExpectInt("setup: the changed objective's ObjectID", Located.ObjectID, 2);
	class'CoopSession'.default.SweepIDs.Length = 0;
	class'CoopSession'.default.SweepHashes.Length = 0;
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.static.SweepInPlace(true);

	Located.ObjState = eObjectiveState_Completed;
	class'CoopSession'.static.SweepInPlace();
	ExpectInts("the batch", class'CoopSession'.default.BatchObjects, Ints(2));
}
