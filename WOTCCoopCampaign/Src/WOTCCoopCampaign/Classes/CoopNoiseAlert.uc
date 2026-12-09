//---------------------------------------------------------------------------------------
//  FILE:    CoopNoiseAlert.uc
//  PURPOSE: A civilian's yell shows on every machine; it stopped the game of the machine that received it.
//           In a campaign mission (popular support 0, XGStrategy) a civilian that runs its behavior tree yells
//           (CivLowSupportMove, HostileCivRoot: DoNoiseAlert). CHL's DoNoiseAlert (X2AIBTDefaultActions, issue #510)
//           gives the yell's frame a visualization bound to the behavior tree's node, a transient object of the
//           machine that ran the civilian; the base game's gives it none. A history sent to another machine carries
//           the delegate's function name without its object, the receiving engine looks the function up on the
//           frame's own context, and its replay stopped the game at the frame with the engine's assertion "Failed to
//           find function BuildVisualizationForNoiseAlert in XComGameStateContext_ChangeContainer" (UnObj.cpp:2456;
//           guest B of run 20261209-031130-test_shared_camera-a8qds90k, the host's civilian yelling in the scamper
//           of a reveal). A host that receives a guest's frames reads them the same way. A history read back from a
//           history file drops the node too, and the call stopped the editor with the same assertion (script test
//           NoiseAlertVisualization, before this repair).
//           After each history this machine reads (CoopTacticalRuleset.OnHistoryRead), before its replay steps to
//           the new frames, every yell frame shows through this class's copy of CHL's visualization, bound by this
//           machine to the class's default object. The copy finds the civilian in the frame, the one unit
//           DoNoiseAlert changes, where CHL's reads the node's unit at the time it visualizes.
//---------------------------------------------------------------------------------------
class CoopNoiseAlert extends Object;

// The description DoNoiseAlert gives its frame (X2AIBTDefaultActions, CHL's and the base game's)
const CHANGE_INFO = "BehaviorTree - DoNoiseAlert";

// Every yell frame of the history shows through BuildVisualization. Returns the yell frames found. Logs the frames it
// bound: the engine's read of a received history takes them back to the delegate the sender bound.
static function int RepairHistory(string Why)
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameStateContext_ChangeContainer Context;
	local string Frames;
	local int i, Found;

	History = `XCOMHISTORY;
	for (i = 0; i < History.GetNumGameStates(); i++)
	{
		// a frame the history no longer holds reads as none (Accessed None on hosts in runs 20261209-042404 to -052643)
		Frame = History.GetGameStateFromHistory(i, eReturnType_Reference);
		if (Frame == none)
		{
			continue;
		}
		Context = XComGameStateContext_ChangeContainer(Frame.GetContext());
		if (Context == none || Context.ChangeInfo != CHANGE_INFO)
		{
			continue;
		}
		Found++;
		if (!Shows(Context))
		{
			Context.BuildVisualizationFn = BuildVisualization;
			Frames @= string(i);
		}
	}
	if (Frames != "")
	{
		`log("noise alert: after" @ Why $ ": the civilians' yells in frames" $ Frames @ "show through the mod's visualization;"
			@ Found @ "yell frame(s) in the history",, 'CoopHandoff');
	}
	return Found;
}

// The frame shows through BuildVisualization. The comparison goes through a delegate: "Context.BuildVisualizationFn ==
// BuildVisualization" read false for a frame RepairHistory had just bound (script test NoiseAlertVisualization).
static function bool Shows(XComGameStateContext_ChangeContainer Context)
{
	local delegate<XComGameStateContext.BuildVisualizationDelegate> Ours;

	Ours = BuildVisualization;
	return Context.BuildVisualizationFn == Ours;
}

// CHL's X2AIBTDefaultActions.BuildVisualizationForNoiseAlert, with the civilian read from the frame: the yell's
// flyover over the civilian
static function BuildVisualization(XComGameState VisualizeGameState)
{
	local X2Action_PlaySoundAndFlyOver SoundAndFlyOver;
	local VisualizationActionMetadata ActionMetadata;
	local XComGameState_Unit UnitState;

	UnitState = Yeller(VisualizeGameState);
	if (UnitState == none)
	{
		return;
	}
	`XCOMHISTORY.GetCurrentAndPreviousGameStatesForObjectID(UnitState.ObjectID, ActionMetadata.StateObject_OldState,
		ActionMetadata.StateObject_NewState, , VisualizeGameState.HistoryIndex);
	ActionMetadata.StateObject_NewState = UnitState;
	ActionMetadata.VisualizeActor = UnitState.GetVisualizer();
	SoundAndFlyOver = X2Action_PlaySoundAndFlyOver(class'X2Action_PlaySoundAndFlyover'.static.AddToVisualizationTree(ActionMetadata,
		VisualizeGameState.GetContext(), false, ActionMetadata.LastActionAdded));
	SoundAndFlyOver.SetSoundAndFlyOverParameters(None, class'X2Action_Yell'.default.m_sYellMessage, '', eColor_Bad);
}

// The civilian who yelled: the one unit CHL's DoNoiseAlert changes in its frame; none in the base game's frame, which
// then shows nothing, as in the base game
static function XComGameState_Unit Yeller(XComGameState Frame)
{
	local XComGameState_Unit Unit;

	foreach Frame.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		break;
	}
	return Unit;
}
