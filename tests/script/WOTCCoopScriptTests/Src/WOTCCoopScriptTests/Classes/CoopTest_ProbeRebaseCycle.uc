// Probe (edit-authority design v2): a guest's whole optimistic cycle on a history the engine changes as in a game. The host
// and the guest build the same campaign (100 supplies). The host's own work spends 20 supplies and creates three
// objectives; its frame is the host's batch. The guest's optimistic research spends 30 supplies and creates a project
// with the ObjectID of the host's first objective. At the batch's "CoopAlign" the guest obliterates its optimistic frame;
// the batch lands as a merge state (XComGameStateNetworkManager.ReceiveMergeGameState); the guest applies its research
// again on top. Then the guest has 50 supplies, one research project, which XComHQ names, the host's three objectives
// under their IDs, and the project's new ObjectID is above all of them: the merge moved the guest's counter past the IDs
// it carried.
// Break: the obliterate or the merge leaves a version of the other's (supplies 70, 80 or 20), or the counter stays below
// the merged IDs (the project would take the ID of the host's second objective).
class CoopTest_ProbeRebaseCycle extends CoopProbeCampaign;

function Run()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<byte> HostBatch;
	local array<int> Objectives;
	local int Optimistic, Again, Index, Frames;

	Build(100);
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', HQ().ObjectID));
	XComHQ.AddResource(Frame, 'Supplies', -20);
	Objectives.AddItem(AddObjective(Frame, eObjectiveState_InProgress).ObjectID);
	Objectives.AddItem(AddObjective(Frame, eObjectiveState_InProgress).ObjectID);
	Objectives.AddItem(AddObjective(Frame, eObjectiveState_InProgress).ObjectID);
	Submit(Frame);
	HostBatch = NewestFrameBytes();

	NewHistory();
	History = `XCOMHISTORY;
	Build(100);
	Index = History.GetCurrentHistoryIndex();
	Frame = NewFrame();
	Optimistic = StartResearch(Frame, 30);
	Submit(Frame);
	ExpectInt("the optimistic project's ObjectID (the host's first objective's)", Optimistic, Objectives[0]);

	History.ObliterateGameStatesFromHistory(History.GetCurrentHistoryIndex() - Index);
	Frames = History.GetNumGameStates();
	`XCOMNETMANAGER.ReceiveMergeGameState(HostBatch, History.GetCurrentHistoryIndex());
	`log("probe: merge after the rollback: frames" @ Frames @ "->" @ History.GetNumGameStates() @ "index"
		@ History.GetCurrentHistoryIndex() @ "supplies" @ HQ().GetSupplies(),, 'CoopProbe');
	ExpectInt("supplies after the merge", HQ().GetSupplies(), 80);

	Frame = NewFrame();
	Again = StartResearch(Frame, 30);
	Submit(Frame);
	`log("probe: the host's objectives" @ IntList(Objectives) @ "; the research applied again took ObjectID" @ Again,, 'CoopProbe');

	ExpectInt("supplies after the research applied again", HQ().GetSupplies(), 50);
	ExpectInt("research projects a class iteration finds", ResearchProjects(), 1);
	ExpectInt("projects XComHQ names", HQ().Projects.Length, 1);
	ExpectInt("the project XComHQ names", HQ().Projects[0].ObjectID, Again);
	ExpectStr("the host's first objective", ClassOf(Objectives[0]), "XComGameState_Objective");
	ExpectStr("the host's second objective", ClassOf(Objectives[1]), "XComGameState_Objective");
	ExpectStr("the host's third objective", ClassOf(Objectives[2]), "XComGameState_Objective");
	Expect(Again > Objectives[2], "the research applied again took ObjectID" @ Again $ ", not above the merged IDs" @ IntList(Objectives));
}
