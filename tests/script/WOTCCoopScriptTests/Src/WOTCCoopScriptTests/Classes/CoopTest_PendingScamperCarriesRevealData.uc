// The frame that makes an AI group pending to scamper carries the group's reveal data. The base game writes that data
// (instigator, cause, concealed units) in place into the group version it fetched before a later frame, the group's first
// sighting, made a newer version; the pending frame copies the newer version and would carry none of it, so the host reads
// no instigator and no concealment wait (CoopTactical.CarryRevealData). A pending frame whose group already holds an
// instigator keeps it.
// Break: CarryRevealData does nothing, reads only the newest version, or overwrites an instigator the frame holds.
class CoopTest_PendingScamperCarriesRevealData extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_AIGroup Stale, Held, NewStale, NewHeld;

	Frame = NewFrame();
	Stale = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Held = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Submit(Frame);

	// the first sighting: a newer version of each group
	Frame = NewFrame();
	XComGameState_AIGroup(Frame.ModifyStateObject(class'XComGameState_AIGroup', Stale.ObjectID)).InitiativePriority = 1;
	XComGameState_AIGroup(Frame.ModifyStateObject(class'XComGameState_AIGroup', Held.ObjectID)).InitiativePriority = 1;
	Submit(Frame);

	// InitiateReflexMoveActivate on the groups fetched before the sighting
	Stale.RevealInstigatorUnitObjectID = 7;
	Stale.DelayedScamperCause = eAC_TakingFire;
	Stale.PreviouslyConcealedUnitObjectIDs.AddItem(9);
	Held.RevealInstigatorUnitObjectID = 5;

	// ProcessReflexMoveActivate's frame; Held's group already carries an instigator
	Frame = NewFrame();
	NewStale = XComGameState_AIGroup(Frame.ModifyStateObject(class'XComGameState_AIGroup', Stale.ObjectID));
	NewStale.bPendingScamper = true;
	NewHeld = XComGameState_AIGroup(Frame.ModifyStateObject(class'XComGameState_AIGroup', Held.ObjectID));
	NewHeld.bPendingScamper = true;
	NewHeld.RevealInstigatorUnitObjectID = 8;
	class'CoopTactical'.static.CarryRevealData(Frame);

	Expect(NewStale.RevealInstigatorUnitObjectID == 7, "the pending frame lost the instigator: " $ NewStale.RevealInstigatorUnitObjectID);
	Expect(NewStale.DelayedScamperCause == eAC_TakingFire, "the pending frame lost the alert cause");
	Expect(NewStale.PreviouslyConcealedUnitObjectIDs.Length == 1 && NewStale.PreviouslyConcealedUnitObjectIDs[0] == 9,
		"the pending frame lost the units whose concealment broke");
	Expect(NewHeld.RevealInstigatorUnitObjectID == 8, "an instigator the pending frame held was replaced: " $ NewHeld.RevealInstigatorUnitObjectID);
	`XCOMHISTORY.CleanupPendingGameState(Frame);
}
