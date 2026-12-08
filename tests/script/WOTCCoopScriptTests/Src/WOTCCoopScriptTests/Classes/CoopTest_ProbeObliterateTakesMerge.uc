// Probe (edit-authority design v2): why a guest rolls its optimistic frames back before the host's batch lands, never
// after. A merge state lands in the history's newest frame (ProbeMergeOverOptimistic), so with an optimistic frame on top
// the host's objects go into that frame; obliterating it then takes them too: the host's objective and its 20 supplies
// are gone with the guest's research.
// Break: the engine puts a merge into a frame of its own (a rollback after the merge would then keep the host's objects).
class CoopTest_ProbeObliterateTakesMerge extends CoopProbeCampaign;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<byte> HostBatch;
	local int HostObjective;

	Build(100);
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', HQ().ObjectID));
	XComHQ.AddResource(Frame, 'Supplies', -20);
	HostObjective = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	AddObjective(Frame, eObjectiveState_InProgress);
	Submit(Frame);
	HostBatch = NewestFrameBytes();

	NewHistory();
	Build(100);
	Frame = NewFrame();
	StartResearch(Frame, 30);
	Submit(Frame);
	`XCOMNETMANAGER.ReceiveMergeGameState(HostBatch, `XCOMHISTORY.GetCurrentHistoryIndex());
	ExpectInt("supplies after the merge over the optimistic frame", HQ().GetSupplies(), 80);

	`XCOMHISTORY.ObliterateGameStatesFromHistory(1);
	`log("probe: the optimistic frame obliterated after the merge: supplies" @ HQ().GetSupplies() @ "; the host's objective"
		@ HostObjective @ "is" @ ClassOf(HostObjective),, 'CoopProbe');
	ExpectInt("supplies after the obliterate", HQ().GetSupplies(), 100);
	ExpectStr("the host's objective after the obliterate", ClassOf(HostObjective), "none");
}
