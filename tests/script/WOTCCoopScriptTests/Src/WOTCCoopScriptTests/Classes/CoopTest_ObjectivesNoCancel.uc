// Two objectives that change state in one frame move the objectives part of the fingerprint (CoopFingerprint).
// Run 20261128-204001-test_story_objectives (fixture soak4): the merge that completed T1_M1_AlienBiotech (ObjectID
// 696, InProgress to Completed) and started T1_M1_AutopsyACaptain (697, NotStarted to InProgress) left the objectives
// part of FORMAT 2 at 613B0FD3. FORMAT 2 summed plain FNV-1a hashes, ((offset ^ ID) * prime ^ state) * prime:
// worked by hand, 696's hash moves from 64B8FAB2 to 63B8F91F (-01000193, the prime) and 697's from 3FB681DC to
// 40B6836F (+01000193), so the sum stays A46F7C8E. FORMAT 3 (Finish) moves it from C74831C1 to 367DE850.
// Break: EndObject adds ObjectHash, not Finish(ObjectHash), to the part (FORMAT 2).
class CoopTest_ObjectivesNoCancel extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Objective Biotech, Autopsy;
	local CoopFingerprint Fp;
	local int Before, After, i;

	Frame = NewFrame();
	for (i = 0; i < 695; i++)
	{
		Frame.CreateNewStateObject(class'CoopTestFiller');
	}
	Biotech = AddObjective(Frame, eObjectiveState_InProgress);
	Autopsy = AddObjective(Frame, eObjectiveState_NotStarted);
	Submit(Frame);
	ExpectInt("setup: the first objective's ObjectID", Biotech.ObjectID, 696);
	ExpectInt("setup: the second objective's ObjectID", Autopsy.ObjectID, 697);
	Fp = new class'CoopFingerprint';
	Before = Fp.ObjectivePart();

	Frame = NewFrame();
	XComGameState_Objective(Frame.ModifyStateObject(class'XComGameState_Objective', Biotech.ObjectID)).ObjState = eObjectiveState_Completed;
	XComGameState_Objective(Frame.ModifyStateObject(class'XComGameState_Objective', Autopsy.ObjectID)).ObjState = eObjectiveState_InProgress;
	Submit(Frame);
	Fp = new class'CoopFingerprint';
	After = Fp.ObjectivePart();
	Expect(After != Before, "the objectives part stayed" @ ToHex(Before) @ "when both objectives changed state");
}
