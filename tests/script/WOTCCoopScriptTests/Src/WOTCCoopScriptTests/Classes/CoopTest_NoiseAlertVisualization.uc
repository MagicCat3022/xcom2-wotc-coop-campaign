// A civilian's yell that another machine sent shows through the mod's visualization. The yell frame is built as CHL's
// DoNoiseAlert builds it (the civilian and an alien's AI data changed, the visualization bound to a behavior tree node)
// and read back from a history file into a new history, as a machine reads the history another machine sent: the read
// drops the node. Called from the frame's context, as the replay calls it, the read frame's visualization stopped the
// editor with the lab's assertion ("Failed to find function BuildVisualizationForNoiseAlert in
// XComGameStateContext_ChangeContainer", UnObj.cpp:2456; guest B of run 20261209-031130-test_shared_camera-a8qds90k).
// After CoopNoiseAlert.RepairHistory it runs the mod's copy. Another change frame keeps its visualization, and the
// yelling civilian is the frame's unit, not a unit the frame does not change.
// In the commandlet this test ends with the template managers' assert, so it runs with the game's templates
// (CoopTemplateTests).
// Break: CoopNoiseAlert.RepairHistory leaves a yell frame's visualization as the sender bound it, binds another change
// frame's, or binds one this machine cannot run (the editor then stops with the assertion), or CoopNoiseAlert.Yeller
// takes a unit the frame does not change.
class CoopTest_NoiseAlertVisualization extends CoopScriptTest;

const HISTORY_FILE = "CoopScriptTest_NoiseAlert";

function Run()
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameState_Unit Civilian, Trooper;
	local XComGameStateContext_ChangeContainer Yell, Other;
	local X2AIBTDefaultActions Node;
	local XComGameState_AIUnitData AIData;
	local int YellIndex, OtherIndex;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_Unit');
	StartInPlay(class'XComGameState_AIUnitData');
	Frame = NewFrame();
	Trooper = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvTrooperM1')));
	Civilian = XComGameState_Unit(Frame.CreateNewStateObject(class'XComGameState_Unit',
		class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('Civilian')));
	AIData = XComGameState_AIUnitData(Frame.CreateNewStateObject(class'XComGameState_AIUnitData'));
	AIData.m_iUnitObjectID = Trooper.ObjectID;
	Submit(Frame);

	// CHL's DoNoiseAlert: the civilian's node, the civilian changed, the trooper's AI data alerted
	Node = new class'X2AIBTDefaultActions';
	Node.m_kUnitState = Civilian;
	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("BehaviorTree - DoNoiseAlert");
	Frame.ModifyStateObject(class'XComGameState_Unit', Civilian.ObjectID);
	Frame.ModifyStateObject(class'XComGameState_AIUnitData', AIData.ObjectID);
	XComGameStateContext_ChangeContainer(Frame.GetContext()).BuildVisualizationFn = Node.BuildVisualizationForNoiseAlert;
	Submit(Frame);
	YellIndex = LastFrame();

	Frame = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Unit Concealment Broken");
	Frame.ModifyStateObject(class'XComGameState_Unit', Trooper.ObjectID);
	XComGameStateContext_ChangeContainer(Frame.GetContext()).BuildVisualizationFn = OtherVisualization;
	Submit(Frame);
	OtherIndex = LastFrame();

	// the receiving machine's read: a new history from the sent one
	Expect(`XCOMHISTORY.WriteHistoryToFile("Logs/", HISTORY_FILE), "the history file was not written");
	XComEditorEngine(class'Engine'.static.GetEngine()).CreateGameStateHistory();
	History = `XCOMHISTORY;
	Expect(History.ReadHistoryFromFile("Logs/", HISTORY_FILE), "the history file was not read");
	Yell = XComGameStateContext_ChangeContainer(History.GetGameStateFromHistory(YellIndex, eReturnType_Reference).GetContext());
	Other = XComGameStateContext_ChangeContainer(History.GetGameStateFromHistory(OtherIndex, eReturnType_Reference).GetContext());
	if (Yell == none || Other == none)
	{
		Expect(false, "the read history lacks the change frames");
		return;
	}

	Expect(!class'CoopNoiseAlert'.static.Shows(Yell), "the yell frame showed through the mod before the repair");
	ExpectInt("yell frames found", class'CoopNoiseAlert'.static.RepairHistory("a partial history"), 1);
	Expect(class'CoopNoiseAlert'.static.Shows(Yell), "the yell frame's visualization stayed as the sender bound it");
	Expect(!class'CoopNoiseAlert'.static.Shows(Other), "another change frame shows through the yell's visualization");
	ExpectInt("the civilian who yelled", class'CoopNoiseAlert'.static.Yeller(History.GetGameStateFromHistory(YellIndex, eReturnType_Reference)).ObjectID, Civilian.ObjectID);
	if (Failure == "")
	{
		// the replay's call, from the frame's context; a frame with no unit shows nothing and needs no visualizer
		Frame = NewFrame();
		Yell.BuildVisualizationFn(Frame);
		History.CleanupPendingGameState(Frame);
	}
	// a second read finds the same frame, already bound
	ExpectInt("yell frames found again", class'CoopNoiseAlert'.static.RepairHistory("a whole history"), 1);
	Expect(class'CoopNoiseAlert'.static.Shows(Yell), "the yell frame lost the mod's visualization on a second read");
}

function OtherVisualization(XComGameState VisualizeGameState);
