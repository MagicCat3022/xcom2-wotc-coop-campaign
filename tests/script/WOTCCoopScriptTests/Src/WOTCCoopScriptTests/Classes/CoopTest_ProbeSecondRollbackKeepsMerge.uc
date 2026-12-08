// Probe (edit-authority design v2): the guest's second rollback after a merge. At "CoopAlign" the guest obliterates its
// optimistic frame and adds an empty frame (CoopSession.AlignHistory); the host's batch lands in that frame; the guest
// applies its research again in a frame on top. When the next batch comes, the guest obliterates only the frames above
// the merge's: the host's objective and supplies stay (80), the research is gone, and applied once more it leaves 50.
// Break: the merge lands in a frame of its own above the padding, or the obliterate reaches below the frames counted
// from the merge (the host's objects would go).
class CoopTest_ProbeSecondRollbackKeepsMerge extends CoopProbeCampaign;

function Run()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<byte> HostBatch;
	local int HostObjective, MergeFrame, Again;

	Build(100);
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', HQ().ObjectID));
	XComHQ.AddResource(Frame, 'Supplies', -20);
	HostObjective = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);
	HostBatch = NewestFrameBytes();

	NewHistory();
	History = `XCOMHISTORY;
	Build(100);
	Frame = NewFrame();
	StartResearch(Frame, 30);
	Submit(Frame);

	History.ObliterateGameStatesFromHistory(1);
	Submit(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: align history"));
	MergeFrame = History.GetCurrentHistoryIndex();
	`XCOMNETMANAGER.ReceiveMergeGameState(HostBatch, MergeFrame);
	ExpectInt("the merge's frame", History.GetCurrentHistoryIndex(), MergeFrame);
	Frame = NewFrame();
	StartResearch(Frame, 30);
	Submit(Frame);
	ExpectInt("supplies with the research applied again", HQ().GetSupplies(), 50);

	History.ObliterateGameStatesFromHistory(History.GetCurrentHistoryIndex() - MergeFrame);
	ExpectInt("supplies after the second rollback", HQ().GetSupplies(), 80);
	ExpectStr("the host's objective after the second rollback", ClassOf(HostObjective), "XComGameState_Objective");
	ExpectInt("research projects after the second rollback", ResearchProjects(), 0);
	Frame = NewFrame();
	Again = StartResearch(Frame, 30);
	Submit(Frame);
	`log("probe: merge in padding frame" @ MergeFrame $ "; after the second rollback and a third apply: supplies"
		@ HQ().GetSupplies() @ "project" @ Again @ "objective" @ HostObjective @ ClassOf(HostObjective),, 'CoopProbe');
	ExpectInt("supplies after the third apply", HQ().GetSupplies(), 50);
	ExpectInt("research projects after the third apply", ResearchProjects(), 1);
}
