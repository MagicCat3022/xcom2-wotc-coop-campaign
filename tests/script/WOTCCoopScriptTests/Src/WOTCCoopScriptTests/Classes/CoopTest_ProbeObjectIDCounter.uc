// Probe (edit-authority design v2): what a guest's dropped frames do to its next ObjectID. History.GetNextObjectID hands
// out an ID each call. A pending frame that created an object and was cleaned up (the guest's frame gate today,
// CoopStrategyRuleset), and a submitted frame that created one and was obliterated (an optimistic frame's rollback), each
// leave the counter where it was after the creation: the next object takes a new ID, never the dropped one.
// Break: CleanupPendingGameState or ObliterateGameStatesFromHistory winds the counter back (the next object would take
// the dropped object's ID).
class CoopTest_ProbeObjectIDCounter extends CoopProbeCampaign;

function Run()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local int First, Second, Pending, AfterCleanup, Dropped, AfterObliterate;

	History = `XCOMHISTORY;
	Build(100);
	First = History.GetNextObjectID();
	Second = History.GetNextObjectID();

	Frame = NewFrame();
	Pending = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	History.CleanupPendingGameState(Frame);
	Frame = NewFrame();
	AfterCleanup = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);

	Frame = NewFrame();
	Dropped = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);
	History.ObliterateGameStatesFromHistory(1);
	Frame = NewFrame();
	AfterObliterate = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);

	`log("probe: GetNextObjectID gave" @ First @ "then" @ Second $ "; a cleaned-up pending frame created" @ Pending
		@ "and the next object took" @ AfterCleanup $ "; an obliterated frame created" @ Dropped @ "and the next object took"
		@ AfterObliterate,, 'CoopProbe');
	ExpectInt("the second GetNextObjectID", Second, First + 1);
	ExpectInt("the object created in the cleaned-up frame", Pending, Second + 1);
	ExpectInt("the object created after the cleaned-up frame", AfterCleanup, Pending + 1);
	ExpectInt("the object created after the obliterated frame", AfterObliterate, Dropped + 1);
	ExpectStr("the dropped object's ID after the obliterate", ClassOf(Dropped), "none");
}
