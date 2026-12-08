// Probe (edit-authority design v2): the clash an optimistic frame left under a merge would cause. The host's history and a
// guest's are built alike, so both hand out the same next ObjectID. The host's frame creates an objective; the guest's
// optimistic frame creates a research project with the same ObjectID. The host's frame reaches the guest as a merge
// state (XComGameStateNetworkManager.ReceiveMergeGameState, the engine's receive path) on top of the optimistic frame:
// the merge's objective takes the place of the guest's project, and XComHQ.Projects names an objective (seen in a game
// as test "client-local-alloc", CoopStrategyRuleset's header).
// Break: the engine keeps the guest's object of that ID (a merge would then be safe over optimistic frames).
class CoopTest_ProbeMergeOverOptimistic extends CoopProbeCampaign;

function Run()
{
	local XComGameState Frame;
	local array<byte> HostBatch;
	local int HostObjective, GuestProject, Frames, Index;

	Build(100);
	Frame = NewFrame();
	HostObjective = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);
	HostBatch = NewestFrameBytes();

	NewHistory();
	Build(100);
	Frame = NewFrame();
	GuestProject = StartResearch(Frame, 30);
	Submit(Frame);
	ExpectInt("the guest's project's ObjectID (the host's objective's)", GuestProject, HostObjective);
	Frames = `XCOMHISTORY.GetNumGameStates();
	Index = `XCOMHISTORY.GetCurrentHistoryIndex();

	`XCOMNETMANAGER.ReceiveMergeGameState(HostBatch, Index);

	`log("probe: merge over an optimistic frame: ObjectID" @ GuestProject @ "is now" @ ClassOf(GuestProject) @ "; frames"
		@ Frames @ "->" @ `XCOMHISTORY.GetNumGameStates() @ "index" @ Index @ "->" @ `XCOMHISTORY.GetCurrentHistoryIndex()
		@ "; XComHQ.Projects" @ HQ().Projects.Length @ "research projects found" @ ResearchProjects(),, 'CoopProbe');
	ExpectStr("the class of the guest's project's ObjectID after the merge", ClassOf(GuestProject), "XComGameState_Objective");
	ExpectInt("research projects a class iteration finds after the merge", ResearchProjects(), 0);
	ExpectInt("projects XComHQ names after the merge", HQ().Projects.Length, 1);
}
