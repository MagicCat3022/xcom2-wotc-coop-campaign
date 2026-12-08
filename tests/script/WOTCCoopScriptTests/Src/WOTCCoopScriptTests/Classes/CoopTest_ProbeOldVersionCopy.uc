// Probe (edit-authority design v2, open fact of v1 section 12): XComGameState.ModifyStateObject(Class, ID, HACK_HistoryIndex)
// makes the new version a copy of the object as it was at that history index. Ann has 5 HP at the campaign's frame and 3
// HP one frame later; a third frame that modifies her with the campaign frame's index gives her 5 HP again, in a new
// frame on top: an append-only undo.
// Break: the history index argument is ignored (the copy is of the newest version, 3 HP).
class CoopTest_ProbeOldVersionCopy extends CoopProbeCampaign;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit Ann, Copy;
	local int Before, Frames;

	Ann = Build(100);
	Before = LastFrame();
	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SetCurrentStat(eStat_HP, 3);
	Submit(Frame);
	Frames = `XCOMHISTORY.GetNumGameStates();

	Frame = NewFrame();
	Copy = XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Ann.ObjectID, Before));
	`log("probe: a version copied from frame" @ Before @ "has" @ int(Copy.GetCurrentStat(eStat_HP)) @ "HP",, 'CoopProbe');
	Submit(Frame);
	ExpectInt("Ann's HP after the copy of her first version", HP(Ann), 5);
	ExpectInt("frames after the copy", `XCOMHISTORY.GetNumGameStates(), Frames + 1);
}
