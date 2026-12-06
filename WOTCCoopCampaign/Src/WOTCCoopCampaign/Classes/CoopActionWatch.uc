//---------------------------------------------------------------------------------------
//  FILE:    CoopActionWatch.uc
//  PURPOSE: Test probe ("@actionwatch SECONDS"): for that long, polls 5 times a second and logs each visualization
//           action class (X2Action is an actor) and each cinematic actor the first time it appears on this
//           machine, so a test can tell whether a story moment (a narrative, a matinee) played here. Each matinee
//           action also logs where it came from (LogMatinee).
//---------------------------------------------------------------------------------------
class CoopActionWatch extends Actor;

var array<name> Seen;
var float EndAt;
var int Polls;
var array<Actor> SeenKey;

static function Start(float Seconds)
{
	local CoopActionWatch Watch;

	Watch = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopActionWatch');
	Watch.EndAt = Watch.WorldInfo.RealTimeSeconds + Seconds;
	Watch.SetTimer(0.2f, true, nameof(Poll));
	`log("actionwatch started for" @ int(Seconds) @ "s",, 'CoopContent');
}

function Note(Actor A, string Kind)
{
	local name C;

	C = A.Class.Name;
	// story and movement actions: every new instance, with its time (the others: the first of each class)
	if (C == 'X2Action_PlayNarrative' || X2Action_PlayMatinee(A) != none || C == 'X2Action_CameraFade' || C == 'X2Action_Interact'
		|| C == 'X2Action_MoveBegin' || C == 'X2Action_StartCinescriptCamera')
	{
		if (SeenKey.Find(A) == INDEX_NONE)
		{
			SeenKey.AddItem(A);
			`log("actionwatch instance" @ C @ "(" $ A.Name $ ")",, 'CoopContent');
			if (X2Action_PlayMatinee(A) != none)
			{
				LogMatinee(X2Action_PlayMatinee(A));
			}
		}
	}
	if (Seen.Find(C) != INDEX_NONE)
	{
		return;
	}
	Seen.AddItem(A.Class.Name);
	`log("actionwatch saw" @ Kind @ A.Class.Name @ "(" $ A.Name $ ")",, 'CoopContent');
}

// The history frames before the action's own (a kismet frame names its op: "Kismet: SeqAct_..."), and for each
// matinee it plays, the events of that matinee's kismet sequence: trigger count, activation time (WorldInfo.TimeSeconds,
// logged here as now=) and the actors that triggered it.
function LogMatinee(X2Action_PlayMatinee Action)
{
	local XComGameStateHistory History;
	local XComGameState FrameState;
	local XComGameStateContext Context;
	local SeqAct_Interp Matinee;
	local SequenceObject Obj;
	local SequenceEvent Evt;
	local int Frame, Index;

	History = `XCOMHISTORY;
	Context = Action.StateChangeContext;
	Frame = Context.AssociatedState != none ? Context.AssociatedState.HistoryIndex : -1;
	`log("actionwatch matinee" @ Action.Name @ "frame=" $ Frame @ "chain=" $ Context.EventChainStartIndex
		@ "now=" $ WorldInfo.TimeSeconds,, 'CoopContent');
	// a frame this machine's history lacks logs as missing: reading its context logged two "Accessed None" per frame (run
	// 20261204-232149-test_parkmatinee_solo, frames 224-236 of an intro matinee)
	for (Index = Max(0, Frame - 12); Index <= Frame; Index++)
	{
		FrameState = History.GetGameStateFromHistory(Index);
		`log("actionwatch matinee frame" @ Index $ ":" @ (FrameState != none ? FrameState.GetContext().SummaryString() : "(missing)"),, 'CoopContent');
	}
	foreach Action.Matinees(Matinee)
	{
		if (Matinee == none)
		{
			continue;
		}
		`log("actionwatch matinee plays" @ Matinee.ObjComment @ PathName(Matinee),, 'CoopContent');
		foreach Matinee.ParentSequence.SequenceObjects(Obj)
		{
			Evt = SequenceEvent(Obj);
			if (Evt != none)
			{
				`log("actionwatch matinee event" @ PathName(Evt)
					@ "name=" $ (SeqEvent_RemoteEvent(Evt) != none ? string(SeqEvent_RemoteEvent(Evt).EventName) : "-")
					@ "triggers=" $ Evt.TriggerCount @ "at=" $ Evt.ActivationTime
					@ "enabled=" $ class'CoopHarness'.static.BoolStr(Evt.bEnabled)
					@ "originator=" $ PathName(Evt.Originator) @ "instigator=" $ PathName(Evt.Instigator),, 'CoopContent');
			}
		}
	}
}

function Poll()
{
	local X2Action Action;
	local SkeletalMeshCinematicActor Cine;

	Polls++;
	foreach AllActors(class'X2Action', Action)
	{
		Note(Action, "action");
	}
	foreach AllActors(class'SkeletalMeshCinematicActor', Cine)
	{
		Note(Cine, "cinematic");
	}
	if (WorldInfo.RealTimeSeconds >= EndAt)
	{
		`log("actionwatch done: polls=" $ Polls @ "classes=" $ Seen.Length,, 'CoopContent');
		ClearTimer(nameof(Poll));
		Destroy();
	}
}
