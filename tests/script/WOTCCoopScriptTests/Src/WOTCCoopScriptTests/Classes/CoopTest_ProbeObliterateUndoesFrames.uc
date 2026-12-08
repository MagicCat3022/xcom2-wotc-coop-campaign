// Probe (edit-authority design v2): a guest's optimistic frames leave its history through
// XComGameStateHistory.ObliterateGameStatesFromHistory, the base game's own undo (XComOnlineEventMgr.SuperSoldierAlertCB,
// XComCharacterCustomization). Two frames go on top of a campaign: the first changes XComHQ, spends 30 of 100 supplies and
// creates a research project; the second takes Ann from 5 to 3 HP. Obliterating both gives back the history's length and
// current index, XComHQ without the project, 100 supplies and Ann's 5 HP; the project is gone from the history and from a
// class iteration.
// Break: the obliterate keeps a version or a created object of the frames it removes.
class CoopTest_ProbeObliterateUndoesFrames extends CoopProbeCampaign;

function Run()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameState_Unit Ann;
	local int Frames, Index, ProjectID;

	History = `XCOMHISTORY;
	Ann = Build(100);
	Frames = History.GetNumGameStates();
	Index = History.GetCurrentHistoryIndex();

	Frame = NewFrame();
	ProjectID = StartResearch(Frame, 30);
	Submit(Frame);
	Frame = NewFrame();
	ChangeUnit(Frame, Ann).SetCurrentStat(eStat_HP, 3);
	Submit(Frame);
	ExpectInt("supplies with the two frames", HQ().GetSupplies(), 70);
	ExpectInt("projects with the two frames", HQ().Projects.Length, 1);
	ExpectInt("Ann's HP with the two frames", HP(Ann), 3);

	History.ObliterateGameStatesFromHistory(2);

	ExpectInt("frames after the obliterate", History.GetNumGameStates(), Frames);
	ExpectInt("current index after the obliterate", History.GetCurrentHistoryIndex(), Index);
	ExpectInt("supplies after the obliterate", HQ().GetSupplies(), 100);
	ExpectInt("projects on XComHQ after the obliterate", HQ().Projects.Length, 0);
	ExpectInt("Ann's HP after the obliterate", HP(Ann), 5);
	ExpectStr("the project's ObjectID after the obliterate", ClassOf(ProjectID), "none");
	ExpectInt("research projects a class iteration finds", ResearchProjects(), 0);
	`log("probe: obliterated 2 frames; frames" @ History.GetNumGameStates() @ "index" @ History.GetCurrentHistoryIndex()
		@ "supplies" @ HQ().GetSupplies() @ "project" @ ProjectID @ ClassOf(ProjectID),, 'CoopProbe');
}
