//---------------------------------------------------------------------------------------
//  FILE:    CoopSharedSteps.uc
//  PURPOSE: Harness commands for shared turns (tests/test_shared.py, CoopSharedTurn): the turn mode a host launches
//           with, the token's request, the End Turn of a shared turn, a move as a click on a tile makes it, a move of the
//           selected soldier through the input state the machine is in (@pathmove), a look at another player's soldier
//           through the HUD's targeting, the camera stack, the token's time limits, a frame whose visualization hangs on
//           one player's machine, a frame this machine shows with a look at a unit (@lookvis), an alert that keeps the
//           squad's concealment, the game's speed, a key pressed through the input (@inputkey), a frame of a given
//           size (@padframe), and a turn's action points given again (@refillap). The waits @waitshared,
//           @waittoken, @waitunit, @waitalien and @lookvis hold the harness's step list (CoopHarness.WaitKind). Unit specs
//           as in CoopContentTests. Result lines use the 'CoopShared' tag.
//---------------------------------------------------------------------------------------
class CoopSharedSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 180;
// @waittoken: the token was met within 30 s in every passing run of the lab
const TOKEN_WAIT_SECONDS = 60;
const LOOK_STEP_SECONDS = 1.5;
// @pathmove: how long the 3D cursor stays on the path's end; the press comes about 2 s after the step, and the result
// LOOK_STEP_SECONDS after the press, so the path stands while the move is pressed
const PATH_HOLD_SECONDS = 4.0;
// @lookvis: the look's action times out after 10 s (X2Action.TimeoutSeconds) and then holds the visualizer for good
const LOOK_VIS_WAIT_SECONDS = 60;
// @clickmove SPEC N quiet: the reachable tiles nearest N tiles out that it tries for a quiet path (QuietPath)
const QUIET_TRIES = 40;

var CoopHarness Harness;
var name Mode;          // the wait under way: 'SharedFree', 'Token', 'Unit', 'Alien', 'LookShot', 'PathMove' or 'LookVis'
var string WaitSpec;    // @waitunit: the unit spec it waits for
var string WaitFailed; // why the wait under way failed at its start (@lookshot found no shooter): its end then stops the run
var float WaitLeft;
var int LookPhase;      // @lookshot: 1 = targeting opened, 2 = confirm sent
var float LookAt;       // @lookshot: WaitLeft when the next phase is due
var int LookUnit, LookTarget, LookAbility, LookFrames;
var bool bLookConfirm;
var int PathPhase;      // @pathmove: 1 = cursor held, 2 = move pressed
var float PathAt;       // @pathmove: WaitLeft when the next phase is due
var int PathUnit, PathFrames;
var int AlienFrom;      // @waitalien: the history length when the step began
var int LookFrame;      // @lookvis: the frame of the look
var float LookStartedAt;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;
	local CoopSharedSteps Steps;
	local CoopTacticalController TC;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "turnmode" && Parts.Length > 1)
	{
		// "@turnmode shared|perplayer": the turn mode this host writes into the missions it launches (CoopTactical.TurnMode;
		// the step drops a saved choice of the Mission turns button for this game)
		class'CoopTactical'.default.TurnMode = (Parts[1] ~= "shared") ? "Shared" : "PerPlayer";
		class'CoopHostSettings'.default.TurnMode = "";
		`log("turn mode set:" @ class'CoopTactical'.default.TurnMode,, 'CoopShared');
	}
	else if (Parts[0] ~= "sharedstate")
	{
		// "@sharedstate": the token as this machine knows it, and where its ruleset waits
		`log(class'CoopSharedTurn'.static.Describe() @ "rules=" $ WhereRules(),, 'CoopShared');
	}
	else if (Parts[0] ~= "tokenrequest")
	{
		// "@tokenrequest": this player asks for the token without an action
		`log("token request step by player" @ class'CoopRole'.static.LocalSlot(),, 'CoopShared');
		class'CoopSharedTurn'.static.RequestToken();
	}
	else if (Parts[0] ~= "sharedready")
	{
		// "@sharedready": this player presses End Turn in a shared turn (ready)
		`log("ready step: End Turn returned" @ class'CoopHarness'.static.BoolStr(XComTacticalController(
			class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput)),, 'CoopShared');
	}
	else if (Parts[0] ~= "waitshared")
	{
		// "@waitshared [S]": until a shared turn runs with the token free, nothing of this player's asked or kept, the
		// last action shown everywhere, and this machine at its newest frame
		EnsureSpawned().StartWait('SharedFree', Parts.Length > 1 ? float(Parts[1]) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "waittoken")
	{
		// "@waittoken [S]": until this machine holds the token and its turn waits for the player's action
		EnsureSpawned().StartWait('Token', Parts.Length > 1 ? float(Parts[1]) : float(TOKEN_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "waitunit" && Parts.Length > 1)
	{
		// "@waitunit SPEC [S]": until a unit matching SPEC exists on this machine. A harness drop is no action: its
		// frames reach a guest with the next sync, after @waitshared and @waitfp on the guest may have passed.
		Steps = EnsureSpawned();
		Steps.WaitSpec = Parts[1];
		Steps.StartWait('Unit', Parts.Length > 2 ? float(Parts[2]) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "lookshot" && Parts.Length > 1)
	{
		// "@lookshot SPEC [confirm]": select that soldier (any player's), compute its standard shot's hit chance on the
		// first target the game offers, open the HUD's targeting for it and read the hit chance it shows; "confirm"
		// then confirms the shot as the HUD's fire button does
		EnsureSpawned().StartLook(Parts[1], Parts.Length > 2 && Parts[2] ~= "confirm");
	}
	else if (Parts[0] ~= "waitalien")
	{
		// "@waitalien [S]": until this machine's history holds the turn-begin frame of a player outside XCom that came after
		// the step began, i.e. the aliens' turn is here (a watcher gets it with the host's first send of that turn)
		EnsureSpawned().StartAlienWait(Parts.Length > 1 ? float(Parts[1]) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "clickmove" && Parts.Length > 2)
	{
		// "@clickmove SPEC N|TARGET|seenby:SHOOTER [quiet]": move that soldier about N tiles, next to the TARGET unit as
		// @moveto does, or to the nearest tile the SHOOTER unit sees (PathSeenBy), as a click on a tile does in a shared
		// turn (CoopTacticalController.PerformPath), then tell whether the gate kept the move and the soldier counts as
		// moving. "quiet" (with N): a path on which the move sets off no sighting of an enemy group and no break of
		// concealment (QuietPath)
		ClickMove(Parts[1], Parts[2], Parts.Length > 3 && Parts[3] ~= "quiet");
	}
	else if (Parts[0] ~= "pathmove" && Parts.Length > 1)
	{
		// "@pathmove TILES": the selected soldier moves about TILES tiles as a player moves it with the mouse: the 3D
		// cursor stays on a tile it can reach (as @hovermove keeps it), then the move button (the right mouse button's
		// press and release) goes to the input state the machine is in. No soldier is selected and no ability opened
		// first. Logs the input state, whether the path cursor and the 3D cursor show, and the path's length, before the
		// press, and whether the move went out or was kept for the token after it
		EnsureSpawned().StartPathMove(int(Parts[1]));
	}
	else if (Parts[0] ~= "cameras")
	{
		// "@cameras": the camera stack and every unit's targeting camera (CoopTacticalRuleset.LogCameras)
		if (Rules() != none)
		{
			Rules().LogCameras("@cameras");
		}
	}
	else if (Parts[0] ~= "pickerstate")
	{
		// "@pickerstate": whether this machine's player has a targeting open (CoopTacticalController.PickerOpen), with
		// the input and the selected soldier
		TC = CoopTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
		if (TC != none)
		{
			`log("pickerstate: open=" $ class'CoopHarness'.static.BoolStr(TC.PickerOpen()) @ "input=" $ TC.GetInputState()
				@ "selected=" $ TC.ControllingUnit.ObjectID,, 'CoopShared');
		}
	}
	else if (Parts[0] ~= "sharedlimits" && Parts.Length > 2)
	{
		// "@sharedlimits shown|cap|lease|idle SECONDS": this machine's ShownWaitSeconds, ShownCapSeconds,
		// LeaseLimitSeconds or TokenIdleSeconds
		SetLimit(Parts[1], int(Parts[2]));
	}
	else if (Parts[0] ~= "hangvis" && Parts.Length > 1)
	{
		// "@hangvis SLOT [camera]": a frame whose visualization never ends by itself on player SLOT's machine
		// (CoopHangAction); "camera": the action first puts a camera with no end of its own on a soldier of that player,
		// as the hidden-movement indicator does
		HangFrame(int(Parts[1]), Parts.Length > 2 && Parts[2] ~= "camera");
	}
	else if (Parts[0] ~= "lookvis" && Parts.Length > 1)
	{
		// "@lookvis SPEC [S]": a frame this machine shows with a look at unit SPEC that ends once its camera has the unit
		// on screen, as the hidden-movement indicator's look does (CoopTestContext.LookSlot), and a wait until this
		// machine has shown it. A camera of a higher priority left on the stack keeps the look's camera from arriving.
		EnsureSpawned().StartLookVis(Parts[1], Parts.Length > 2 ? float(Parts[2]) : float(LOOK_VIS_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "keptalert" && Parts.Length > 2)
	{
		// "@keptalert SPEC BY": unit BY's attack alerts unit SPEC and the squad stays concealed, as when a Reaper's shot
		// from Shadow keeps its concealment (XComGameState_Unit.OnAbilityActivated): SPEC's group queues its scamper,
		// which waits until the squad's concealment breaks
		KeptAlert(Parts[1], Parts[2]);
	}
	else if (Parts[0] ~= "slomo" && Parts.Length > 1)
	{
		// "@slomo F": this machine's game runs at F times its speed (GameInfo.SetGameSpeed, the slomo cheat)
		class'WorldInfo'.static.GetWorldInfo().Game.SetGameSpeed(float(Parts[1]));
		`log("game speed" @ class'WorldInfo'.static.GetWorldInfo().TimeDilation,, 'CoopShared');
	}
	else if (Parts[0] ~= "inputkey" && Parts.Length > 1 && (Parts[1] ~= "Escape" || Parts[1] ~= "Enter" || Parts[1] ~= "RightClick"))
	{
		// "@inputkey Escape|Enter|RightClick": a press and release of that key (RightClick: the right mouse button)
		// through this machine's input, as the keyboard and mouse send them: the screens first (the tactical HUD closes
		// its targeting for Escape and the right button, confirms it for Enter), then the input state (CoopTacticalInput).
		// A red screen on top of the stack takes the key (XComInputBase.InputEvent), so the step closes every red screen
		// first, in the same frame as the key (InputKey).
		InputKey(Parts[1] ~= "Escape" ? class'UIUtilities_Input'.const.FXS_KEY_ESCAPE
			: (Parts[1] ~= "Enter" ? class'UIUtilities_Input'.const.FXS_KEY_ENTER : class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN), Parts[1]);
	}
	else if (Parts[0] ~= "padframe" && Parts.Length > 1)
	{
		// "@padframe KB": a frame that adds a test object of KB kilobytes that do not compress (XComGameState_CoopTestPad),
		// so the frames this machine streams next are that much larger (test_shared_link_stream)
		PadFrame(int(Parts[1]));
	}
	else if (Parts[0] ~= "refillap" && Parts.Length > 1)
	{
		// "@refillap SPEC": every unit matching SPEC (CoopContentTests.UnitMatches) gets its turn's standard action
		// points again, in one frame of this machine (RefillActionPoints)
		RefillActionPoints(Parts[1]);
	}
	else
	{
		return false;
	}
	return true;
}

// A red screen came on the stack between a @closescreen UIRedScreen and the key a second later (run
// 20261208-181340-test_shared_picker-pp7tc5s0, A at 119.42), so the red screens close right before the key goes in. A
// player never sees one (the game runs with -noRedScreens); the log line says whether one was closed.
static function InputKey(int Key, string KeyName)
{
	local XComTacticalInput TacticalInput;

	TacticalInput = XComTacticalInput(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().PlayerInput);
	if (TacticalInput == none)
	{
		`log("inputkey" @ KeyName $ ": no tactical input",, 'CoopShared');
		return;
	}
	`log("inputkey" @ KeyName $ ": press and release in input state" @ TacticalInput.GetStateName()
		@ "red screens closed=" $ class'CoopHarness'.static.BoolStr(class'CoopContentTests'.static.CloseRedScreens()),, 'CoopShared');
	LogInputGates(TacticalInput, Key);
	TacticalInput.InputEvent(Key, class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
	TacticalInput.InputEvent(Key, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
}

// Why a key may not reach the HUD (diagnosis): the gates XComInputBase.InputEvent and the screen stack apply to it
static function LogInputGates(XComTacticalInput TacticalInput, int Key)
{
	local XComPresentationLayer Pres;
	local UIScreen Screen;
	local string Text;
	local int i;

	Pres = XComPresentationLayer(XComTacticalController(TacticalInput.Outer).Pres);
	if (Pres == none)
	{
		return;
	}
	for (i = Pres.ScreenStack.Screens.Length - 1; i >= 0; i--)
	{
		Screen = Pres.ScreenStack.Screens[i];
		Text $= (Text == "" ? "" : ", ") $ (Screen == none ? "none" : string(Screen.Class.Name) $ "(" $ (Screen.AcceptsInput() ? "A" : "-")
			$ (Screen.EvaluatesInput() ? "E" : "-") $ (Screen.ConsumesInput() ? "C" : "-") $ (Screen.bIsInited ? "I" : "-") $ ")");
	}
	`log("inputkey gates: mouse=" $ class'CoopHarness'.static.BoolStr(Pres.Get2DMovie().IsMouseActive())
		@ "inRange=" $ class'CoopHarness'.static.BoolStr(TacticalInput.IsEventWithinInputTypeRange(Key))
		@ "stackBlocked=" $ class'CoopHarness'.static.BoolStr(Pres.ScreenStack.IsInputBlocked)
		@ "pauseMenu=" $ class'CoopHarness'.static.BoolStr(Pres.IsPauseMenuRaised())
		@ "menuRaised=" $ class'CoopHarness'.static.BoolStr(Pres.GetTacticalHUD().IsMenuRaised())
		@ "stack: " $ Text,, 'CoopShared');
}

static function CoopSharedSteps EnsureSpawned()
{
	local CoopSharedSteps Steps;
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.AllActors(class'CoopSharedSteps', Steps)
	{
		return Steps;
	}
	return World.Spawn(class'CoopSharedSteps');
}

static function SetLimit(string Kind, int Seconds)
{
	if (Kind ~= "shown")
	{
		class'CoopSharedTurn'.default.ShownWaitSeconds = Seconds;
	}
	else if (Kind ~= "cap")
	{
		class'CoopSharedTurn'.default.ShownCapSeconds = Seconds;
	}
	else if (Kind ~= "lease")
	{
		class'CoopSharedTurn'.default.LeaseLimitSeconds = Seconds;
	}
	else if (Kind ~= "idle")
	{
		class'CoopSharedTurn'.default.TokenIdleSeconds = Seconds;
	}
	`log("shared limits: shown=" $ class'CoopSharedTurn'.default.ShownWaitSeconds @ "cap=" $ class'CoopSharedTurn'.default.ShownCapSeconds
		@ "lease=" $ class'CoopSharedTurn'.default.LeaseLimitSeconds @ "idle=" $ class'CoopSharedTurn'.default.TokenIdleSeconds,, 'CoopShared');
}

// A frame of this machine (it changes nothing) that player Slot's machine shows with a visualization action that never
// ends by itself (CoopTestContext.HangSlot); bCamera: with a camera on a soldier of that player.
static function HangFrame(int Slot, bool bCamera)
{
	local CoopTestContext Context;
	local XComGameState_Unit Unit;

	Context = CoopTestContext(class'CoopTestContext'.static.CreateXComGameStateContext());
	Context.ChangeInfo = "Coop test: a visualization that hangs for player" @ Slot;
	Context.HangSlot = Slot;
	if (bCamera)
	{
		Unit = class'CoopContentTests'.static.FindUnit("owner:" $ Slot);
	}
	Context.HangCameraUnit = (Unit != none) ? Unit.ObjectID : 0;
	`log("hangvis: frame" @ `XCOMHISTORY.GetNumGameStates() @ "hangs on player" @ Slot $ "'s machine, submitted="
		$ class'CoopHarness'.static.BoolStr(SubmitTestFrame(Context)) @ "camera unit=" $ Context.HangCameraUnit,, 'CoopShared');
}

// Submits a frame of the context that changes nothing (it writes the battle data unchanged).
static function bool SubmitTestFrame(CoopTestContext Context)
{
	local XComGameState NewGameState;
	local XComGameState_BattleData BattleData;

	NewGameState = `XCOMHISTORY.CreateNewGameState(true, Context);
	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	NewGameState.ModifyStateObject(class'XComGameState_BattleData', BattleData.ObjectID);
	return `TACTICALRULES.SubmitGameState(NewGameState);
}

// A frame with a new XComGameState_CoopTestPad of KB kilobytes of values from a linear congruential generator, which a
// binary delta or a compressor cannot shrink.
static function PadFrame(int KB)
{
	local XComGameState NewGameState;
	local XComGameState_CoopTestPad Pad;
	local int Value, i;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: padding of" @ KB @ "KB");
	Pad = XComGameState_CoopTestPad(NewGameState.CreateNewStateObject(class'XComGameState_CoopTestPad'));
	Value = `XCOMHISTORY.GetNumGameStates();
	for (i = 0; i < KB * 256; i++)
	{
		Value = Value * 1103515245 + 12345;
		Pad.Data.AddItem(Value);
	}
	`log("padframe: frame" @ `XCOMHISTORY.GetNumGameStates() @ "holds" @ KB @ "KB, submitted="
		$ class'CoopHarness'.static.BoolStr(`TACTICALRULES.SubmitGameState(NewGameState)),, 'CoopShared');
}

// Every unit matching Spec gets its turn's standard action points again (XComGameState_Unit.GiveStandardActionPoints),
// in one change frame, as a turn's start gives them. A soldier that spent them can act again in the same turn whatever
// the map: in test_shared_picker Bob's soldier that shot keeps its target, and with its action points back it has one
// for Bob's last targeting.
static function RefillActionPoints(string Spec)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit, Changed;
	local string IDs;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: action points given again to" @ Spec);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (class'CoopContentTests'.static.UnitMatches(Unit, Spec))
		{
			Changed = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
			Changed.GiveStandardActionPoints();
			IDs $= (IDs == "" ? "" : ",") $ Unit.ObjectID $ ":" $ Changed.ActionPoints.Length;
		}
	}
	if (IDs == "")
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		`log("refillap" @ Spec $ ": no unit matching",, 'CoopShared');
		return;
	}
	`log("refillap" @ Spec $ ": units [" $ IDs $ "] (unit:action points), submitted="
		$ class'CoopHarness'.static.BoolStr(`TACTICALRULES.SubmitGameState(NewGameState)),, 'CoopShared');
}

function StartLookVis(string Spec, float Seconds)
{
	local CoopTestContext Context;
	local XComGameState_Unit Unit;
	local bool bSubmitted;

	LookFrame = `XCOMHISTORY.GetNumGameStates();
	LookStartedAt = WorldInfo.RealTimeSeconds;
	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit != none)
	{
		Context = CoopTestContext(class'CoopTestContext'.static.CreateXComGameStateContext());
		Context.ChangeInfo = "Coop test: a look at unit" @ Unit.ObjectID;
		Context.LookSlot = class'CoopRole'.static.LocalSlot();
		Context.LookUnit = Unit.ObjectID;
		bSubmitted = SubmitTestFrame(Context);
	}
	`log("lookvis: frame" @ LookFrame @ "looks at unit" @ ((Unit != none) ? Unit.ObjectID : 0) @ "on this machine, submitted="
		$ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopShared');
	StartWait('LookVis', Seconds);
}

static function KeptAlert(string Spec, string By)
{
	local XComGameState_Unit Target, Source;
	local X2AIBTBehaviorTree Trees;

	Target = class'CoopContentTests'.static.FindUnit(Spec);
	Source = class'CoopContentTests'.static.FindUnit(By);
	if (Target == none || Source == none)
	{
		`log("keptalert failed: unit=" $ Spec $ "/" $ (Target != none) @ "by=" $ By $ "/" $ (Source != none),, 'CoopShared');
		return;
	}
	class'XComGameState_Unit'.static.UnitAGainsKnowledgeOfUnitB(Target, Source, `XCOMHISTORY.GetGameStateFromHistory(-1), eAC_TakingFire, false);
	Trees = `BEHAVIORTREEMGR;
	`log("keptalert: unit" @ Target.ObjectID @ "alerted by unit" @ Source.ObjectID @ "queued=" $ Trees.ActiveBTQueue.Length
		@ "concealmentwait=" $ class'CoopHarness'.static.BoolStr(Trees.bWaitingOnSquadConcealment)
		@ "squadconcealed=" $ class'CoopHarness'.static.BoolStr(Trees.XComPlayerIsConcealed()),, 'CoopShared');
}

static function CoopTacticalRuleset Rules()
{
	return class'CoopSharedTurn'.static.Rules();
}

static function string WhereRules()
{
	return (Rules() != none) ? Rules().WhereWaiting() : "none";
}

static function ClickMove(string Spec, string Where, optional bool bQuiet)
{
	local XComGameState_Unit Unit, Target;
	local XGUnit Vis;
	local CoopTacticalController TC;
	local array<TTile> Path;
	local bool bResult;
	local string Seen;
	local GameRulesCache_VisibilityInfo Info;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	TC = CoopTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (Vis != none && string(int(Where)) == Where && bQuiet)
	{
		QuietPath(Unit, Vis, int(Where), Path);
	}
	else if (Vis != none && string(int(Where)) == Where)
	{
		class'CoopContentTests'.static.PathOfLength(Unit, Vis, int(Where), Path);
	}
	else if (Vis != none && Left(Where, 7) ~= "seenby:")
	{
		Target = class'CoopContentTests'.static.FindUnit(Mid(Where, 7));
		if (Target != none)
		{
			PathSeenBy(Unit, Vis, Target, Path);
		}
	}
	else if (Vis != none)
	{
		Target = class'CoopContentTests'.static.FindUnit(Where);
		if (Target != none)
		{
			class'CoopContentTests'.static.PathNear(Vis, Target, Path);
		}
	}
	if (TC == none || Rules() == none || Path.Length < 2)
	{
		`log("clickmove failed: unit=" $ Spec $ "/" $ (Vis != none) @ "to=" $ Where @ "path=" $ Path.Length,, 'CoopShared');
		return;
	}
	if (Target != none && Left(Where, 7) ~= "seenby:")
	{
		// the game's sight from the end of the path to the shooter, and the shooter's reserved actions (overwatch)
		`TACTICALRULES.VisibilityMgr.GetVisibilityInfoFromRemoteLocation(Unit.ObjectID, Path[Path.Length - 1], Target.ObjectID, Info);
		Seen = " seenby=" $ Target.ObjectID @ "shooterat=" $ class'CoopContentTests'.static.TileStr(Target.TileLocation)
			@ "reserve=" $ Target.ReserveActionPoints.Length @ "basic=" $ class'CoopHarness'.static.BoolStr(Info.bVisibleBasic)
			@ "gameplay=" $ class'CoopHarness'.static.BoolStr(Info.bVisibleGameplay)
			@ "defaulttodefault=" $ class'CoopHarness'.static.BoolStr(Info.bVisibleDefaultToDefault);
	}
	bResult = TC.SharedMove(Vis, Path, true);
	`log("clickmove unit=" $ Unit.ObjectID @ "returned=" $ class'CoopHarness'.static.BoolStr(bResult)
		@ "kept=" $ class'CoopHarness'.static.BoolStr(class'CoopSharedTurn'.default.bPending && class'CoopSharedTurn'.default.PendingSource == Unit.ObjectID)
		@ "moving=" $ class'CoopHarness'.static.BoolStr(Vis.m_bIsMoving) @ "to=" $ Path[Path.Length - 1].X $ "," $ Path[Path.Length - 1].Y
		$ "," $ Path[Path.Length - 1].Z @ "concealed=" $ class'CoopHarness'.static.BoolStr(Unit.IsConcealed()) $ Seen,, 'CoopShared');
}

// Path: a path of the unit to the reachable tile nearest it that Shooter sees from its own tile (PathSeenFrom).
static function PathSeenBy(XComGameState_Unit Unit, XGUnit Vis, XComGameState_Unit Shooter, out array<TTile> Path)
{
	PathSeenFrom(Unit, Vis, Shooter.TileLocation, `METERSTOUNITS(Shooter.GetVisibilityRadius()), Path);
}

// Path: a path of the unit to the reachable tile nearest it that a unit on tile From sees within Radius (unreal units)
// and with no peek at either end, as an overwatch shot needs (X2Condition_Visibility.bDisablePeeksOnMovement); empty when
// it sees none. A tile on From's floor comes first: a mover that ended four floors under the trooper drew no overwatch
// shot (run 20261202-011650-test_shared_turn-iks5xua1).
static function PathSeenFrom(XComGameState_Unit Unit, XGUnit Vis, TTile From, float Radius, out array<TTile> Path)
{
	local array<TTile> All;
	local TTile Best, T;
	local GameRulesCache_VisibilityInfo Info;
	local int Score, BestScore;
	local bool bFound;

	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	BestScore = 1000000;
	foreach All(T)
	{
		Score = Abs(T.Z - From.Z) * 1000 + Max(Abs(T.X - Unit.TileLocation.X), Abs(T.Y - Unit.TileLocation.Y)) * 10
			+ Abs(T.Z - Unit.TileLocation.Z);
		if (T == Unit.TileLocation || T == From)
		{
			continue;
		}
		if (Score >= BestScore || !`XWORLD.CanSeeTileToTile(From, T, Info) || !Info.bClearLOS
			|| !Info.bVisibleDefaultToDefault || Info.DefaultTargetDist > Square(Radius))
		{
			continue;
		}
		Best = T;
		BestScore = Score;
		bFound = true;
	}
	if (bFound)
	{
		Vis.m_kReachableTilesCache.BuildPathToTile(Best, Path);
	}
}

// Path: a path of the unit to a reachable tile about Tiles tiles away (as PathOfLength) on which the move sets off
// nothing a player must see: from no tile of it does the soldier see a unit of an enemy group no soldier has seen (the
// game's first sighting of the group, with a look at it: XComGameState_BattleData.CheckFirstSightingOfSpecificEnemyFromViewer),
// on none does an enemy see a concealed soldier within its detection distance (a break of the squad's concealment:
// XComGameState_Unit.OnUnitEnteredTile), and from its end the soldier sees no world narrative (a voice line with a look
// at it: XComGameState_WorldNarrativeTracker.OnUnitMoveFinished). Ann's 3-tile move sighted a group in run
// 20261208-181340-test_shared_picker-pp7tc5s0, and Bob's 2-tile move saw a world narrative in run
// 20261208-233230-test_shared_picker-gq_fjs6p ("World Narrative Seen"); each closed the partner's targeting. The nearest
// tiles to the length come first; empty when none of the first QUIET_TRIES is quiet. Logs the tiles it passed over and why.
static function QuietPath(XComGameState_Unit Unit, XGUnit Vis, int Tiles, out array<TTile> Path)
{
	local array<TTile> All;
	local TTile From;
	local string Why, FirstWhy;
	local int Score, BestScore, Best, Try, i;

	FirstWhy = "";
	From = Unit.TileLocation;
	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	for (Try = 0; Try < QUIET_TRIES; Try++)
	{
		Best = INDEX_NONE;
		BestScore = 1000000;
		for (i = 0; i < All.Length; i++)
		{
			Score = Abs(Max(Abs(All[i].X - From.X), Abs(All[i].Y - From.Y)) - Tiles) * 10 + Abs(All[i].Z - From.Z);
			if (Score < BestScore && All[i] != From)
			{
				Best = i;
				BestScore = Score;
			}
		}
		if (Best == INDEX_NONE)
		{
			break;
		}
		Path.Length = 0;
		Vis.m_kReachableTilesCache.BuildPathToTile(All[Best], Path);
		Why = "no path";
		if (Path.Length > 1 && !LoudOn(Unit, Path, Why))
		{
			`log("clickmove quiet: tile" @ class'CoopContentTests'.static.TileStr(All[Best]) @ "after" @ Try
				@ "loud tiles" $ (FirstWhy != "" ? " (first: " $ FirstWhy $ ")" : ""),, 'CoopShared');
			return;
		}
		FirstWhy = (FirstWhy == "") ? class'CoopContentTests'.static.TileStr(All[Best]) $ ":" @ Why : FirstWhy;
		All.Remove(Best, 1);
	}
	Path.Length = 0;
	`log("clickmove quiet: no quiet tile in" @ Try @ "tries (first: " $ FirstWhy $ ")",, 'CoopShared');
}

// A move of the unit along Path sets off a sighting of an enemy group, a break of its concealment or a world narrative
// (QuietPath); Why names the tile and what it sets off. The game's sight from each tile of the path counts peeks
// (GetVisibilityInfoFromRemoteLocation); an enemy's sight of the tile is the world's, both ways and a tile beyond its
// detection distance, to spare.
static function bool LoudOn(XComGameState_Unit Unit, array<TTile> Path, out string Why)
{
	local XComGameState_Unit Enemy;
	local XComGameState_AIGroup Group;
	local GameRulesCache_VisibilityInfo Info;
	local float Detection;
	local int i;

	for (i = 1; i < Path.Length; i++)
	{
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Enemy)
		{
			if (!Enemy.IsAlive() || Enemy.bRemovedFromPlay || !Unit.IsEnemyUnit(Enemy))
			{
				continue;
			}
			Group = Enemy.GetGroupMembership();
			if (Group != none && !Group.EverSightedByEnemy
				&& `TACTICALRULES.VisibilityMgr.GetVisibilityInfoFromRemoteLocation(Unit.ObjectID, Path[i], Enemy.ObjectID, Info)
				&& (Info.bVisibleBasic || Info.bVisibleGameplay))
			{
				Why = "on" @ class'CoopContentTests'.static.TileStr(Path[i]) @ "sees unit" @ Enemy.ObjectID @ "of group"
					@ Group.ObjectID $ ", never sighted";
				return true;
			}
			if (Unit.IsConcealed())
			{
				Detection = Unit.GetConcealmentDetectionDistance(Enemy) + `TILESTOUNITS(1);
				if (SeesTile(Enemy.TileLocation, Path[i], Detection) || SeesTile(Path[i], Enemy.TileLocation, Detection))
				{
					Why = "on" @ class'CoopContentTests'.static.TileStr(Path[i]) @ "within the detection distance of unit"
						@ Enemy.ObjectID;
					return true;
				}
			}
		}
	}
	return NarrativeSeenFrom(Unit, Path[Path.Length - 1], Why);
}

// From tile End the unit would see a world narrative the map holds, as XComGameState_WorldNarrativeTracker judges it at
// the end of a move: the game's sight of the narrative's actor, within the unit's sight radius times the actor's range.
// A narrative already played or on cooldown (the tracker keeps those private) counts too; the world's sight as well, to
// spare.
static function bool NarrativeSeenFrom(XComGameState_Unit Unit, TTile End, out string Why)
{
	local XComGameState_WorldNarrativeActor Narrative;
	local X2WorldNarrativeActor Actor;
	local GameRulesCache_VisibilityInfo Info;
	local float Range;
	local bool bSeen;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_WorldNarrativeActor', Narrative)
	{
		Actor = X2WorldNarrativeActor(Narrative.GetVisualizer());
		if (Actor == none || Actor.NarrativeMoment == none)
		{
			continue;
		}
		Range = `METERSTOUNITS(Unit.GetVisibilityRadius()) * Narrative.GetSightRangePct();
		if (VSizeSq(`XWORLD.GetPositionFromTileCoordinates(Narrative.TileLocation) - `XWORLD.GetPositionFromTileCoordinates(End)) >= Square(Range))
		{
			continue;
		}
		bSeen = `TACTICALRULES.VisibilityMgr.GetVisibilityInfoFromRemoteLocation(Unit.ObjectID, End, Narrative.ObjectID, Info)
			&& (Info.bVisibleBasic || Info.bVisibleGameplay);
		if (bSeen || SeesTile(End, Narrative.TileLocation, Range))
		{
			Why = "from" @ class'CoopContentTests'.static.TileStr(End) @ "sees world narrative" @ Narrative.ObjectID;
			return true;
		}
	}
	return false;
}

// The world's sight from tile A to tile B within Radius (unreal units)
static function bool SeesTile(TTile A, TTile B, float Radius)
{
	local GameRulesCache_VisibilityInfo Info;

	`XWORLD.CanSeeTileToTile(A, B, Info);
	return (Info.bClearLOS || Info.bVisibleBasic) && Info.DefaultTargetDist <= Square(Radius);
}

function StartWait(name Kind, float Seconds)
{
	Mode = Kind;
	WaitLeft = Seconds;
	WaitFailed = "";
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ int(Seconds),, 'CoopShared');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

function StartAlienWait(float Seconds)
{
	AlienFrom = class'CoopSharedTurn'.static.Frames();
	StartWait('Alien', Seconds);
}

// The newest turn-begin frame, after the history length From, of a player who is not on the XCom team: -1 when none.
static function int AlienTurnFrame(int From)
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule Context;
	local XComGameState_Player Player;
	local int i;

	History = `XCOMHISTORY;
	for (i = History.GetNumGameStates() - 1; i >= From; --i)
	{
		Context = XComGameStateContext_TacticalGameRule(History.GetGameStateFromHistory(i).GetContext());
		if (Context == none || Context.GameRuleType != eGameRule_PlayerTurnBegin)
		{
			continue;
		}
		Player = XComGameState_Player(History.GetGameStateForObjectID(Context.PlayerRef.ObjectID,, i));
		if (Player != none && Player.GetTeam() != eTeam_XCom)
		{
			return i;
		}
	}
	return -1;
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local bool bMet;

	// a Chosen's first reveal card holds the game until a player clicks it away; the bot does
	Harness.CloseChosenReveal();
	switch (Mode)
	{
	case 'SharedFree':
		bMet = SharedFree();
		break;
	case 'Alien':
		bMet = AlienTurnFrame(AlienFrom) >= 0;
		if (bMet)
		{
			`log("waitalien: the aliens' turn is here at frame" @ AlienTurnFrame(AlienFrom),, 'CoopShared');
		}
		break;
	case 'Token':
		bMet = class'CoopSharedTurn'.static.LocalHolds(Rules()) && Rules().AtDecisionPoint();
		break;
	case 'Unit':
		bMet = class'CoopContentTests'.static.FindUnit(WaitSpec) != none;
		break;
	case 'LookShot':
		bMet = LookStep();
		break;
	case 'PathMove':
		bMet = PathStep();
		break;
	case 'LookVis':
		bMet = !class'XComGameStateVisualizationMgr'.static.VisualizerBusy()
			&& `XCOMVISUALIZATIONMGR.GetCurrenHistoryFrame() >= LookFrame;
		if (bMet)
		{
			`log("lookvis: frame" @ LookFrame @ "shown after" @ (WorldInfo.RealTimeSeconds - LookStartedAt) @ "s",, 'CoopShared');
		}
		break;
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		`log("wait" @ Mode @ (bMet ? ((WaitFailed != "") ? "FAILED:" @ WaitFailed : "met") : "TIMEOUT") @ class'CoopSharedTurn'.static.Describe()
			@ "rules=" $ WhereRules(),, 'CoopHarness');
		// a result other than "met" stops the run at this step (coopkit.runner)
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result",
			bMet ? ((WaitFailed != "") ? WaitFailed : "met") : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// The token is free, nothing of this player's is asked or kept, every guest has shown the last action (the host says so
// only after its shown wait), and this machine runs or shows the newest frame.
static function bool SharedFree()
{
	local CoopTacticalRuleset R;

	R = Rules();
	if (R == none || !class'CoopTactical'.static.SharedTurns() || !class'CoopSharedTurn'.default.bTurnActive
		|| class'CoopSharedTurn'.default.Holder != class'CoopSharedTurn'.const.NOBODY
		|| class'CoopSharedTurn'.default.Phase != class'CoopSharedTurn'.const.PHASE_FREE
		|| class'CoopSharedTurn'.default.Queue.Length > 0 || class'CoopSharedTurn'.default.bRequested
		|| class'CoopSharedTurn'.default.bPending)
	{
		return false;
	}
	if (class'CoopRole'.static.IsHost())
	{
		return class'CoopSharedTurn'.static.FreeForHost(R);
	}
	return R.IsInState('PerformingReplay') && R.CoopReplay().CurrentHistoryFrame >= class'CoopSharedTurn'.static.Frames() - 1
		&& !class'XComGameStateVisualizationMgr'.static.VisualizerBusy();
}

// @lookshot, at once: the unit selected, its standard shot's hit chance on the first living unit among the targets the
// game offers (the call the shot HUD makes), and the HUD's targeting opened for that shot on that unit.
function StartLook(string Spec, bool bConfirm)
{
	local XComGameState_Unit Unit;
	local XComTacticalController PC;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local XComGameState_Ability Ability;
	local ShotBreakdown Breakdown;
	local UITacticalHUD HUD;
	local StateObjectReference TargetRef;
	local XComGameState_Unit Target;
	local bool bSelected, bFound;
	local int Index, i;

	bLookConfirm = bConfirm;
	LookPhase = 0;
	PC = XComTacticalController(GetALocalPlayerController());
	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none || PC == none)
	{
		// the run stops here, not at the end with a check that finds no targeting (runs 20261209-031130-...-hrrs3vjm
		// and 20261209-033000-...-7tkwr92b of test_shared_picker failed at their last check)
		`log("lookshot failed: no unit matching" @ Spec,, 'CoopShared');
		StartWait('LookShot', 0.5f);
		WaitFailed = "no unit matching" @ Spec;
		return;
	}
	// A player closes the shot HUD (Escape) before selecting another soldier. The HUD selects an ability again only
	// when its index changes, so a selection under the raised HUD keeps the last soldier's targeting, and a confirm then
	// commits that soldier's targeting camera.
	HUD = XComPresentationLayer(PC.Pres).GetTacticalHUD();
	if (HUD != none && HUD.IsMenuRaised())
	{
		HUD.CancelTargetingAction();
	}
	bSelected = PC.Visualizer_SelectUnit(Unit);
	if (`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
	{
		foreach Cache.AvailableActions(Action)
		{
			Ability = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
			if (Ability != none && Ability.GetMyTemplateName() == 'StandardShot' && Action.AvailableTargets.Length > 0)
			{
				bFound = true;
				break;
			}
		}
	}
	if (!bFound)
	{
		`log("lookshot failed: unit" @ Unit.ObjectID @ "has no standard shot with a target (selected="
			$ class'CoopHarness'.static.BoolStr(bSelected) $ ")",, 'CoopShared');
		StartWait('LookShot', 0.5f);
		WaitFailed = "unit" @ Unit.ObjectID @ "has no standard shot with a target";
		return;
	}
	// The game offers destructibles first (XComGameState_Ability.SortAvailableTargets), at a hidden hit chance of 100
	// that the HUD's reticle shows as none: a gas canister in reach took the look of run
	// 20261210-072205-test_shared_link_stream-x40sf_rf (target 2970, aim -99). The shooter: spec asks for a living target.
	TargetRef = Action.AvailableTargets[0].PrimaryTarget;
	for (i = 0; i < Action.AvailableTargets.Length; i++)
	{
		Target = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Action.AvailableTargets[i].PrimaryTarget.ObjectID));
		if (Target != none && Target.IsAlive())
		{
			TargetRef = Action.AvailableTargets[i].PrimaryTarget;
			break;
		}
	}
	class'XComGameState_Ability'.static.LookupShotBreakdown(Unit.GetReference(), TargetRef, Action.AbilityObjectRef, Breakdown);
	LookUnit = Unit.ObjectID;
	LookTarget = TargetRef.ObjectID;
	LookAbility = Action.AbilityObjectRef.ObjectID;
	LookFrames = class'CoopSharedTurn'.static.Frames();
	`log("lookshot unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
		@ "controller=" $ class'CoopSharedTurn'.static.ControllerOfUnit(Unit) @ "local=" $ class'CoopRole'.static.LocalSlot()
		@ "selected=" $ class'CoopHarness'.static.BoolStr(bSelected) @ "target=" $ TargetRef.ObjectID
		@ "hit=" $ Breakdown.FinalHitChance @ "crit=" $ Breakdown.ResultTable[eHit_Crit] @ "frame=" $ (LookFrames - 1),, 'CoopShared');
	Index = -1;
	if (HUD != none && HUD.m_kAbilityHUD != none)
	{
		HUD.m_kAbilityHUD.UpdateAbilitiesArray();
		Index = HUD.m_kAbilityHUD.GetAbilityIndexByName('StandardShot');
		if (Index >= 0)
		{
			HUD.m_kAbilityHUD.DirectSelectAbility(Index);
			// the HUD's targeting starts on its own first target; step it to the unit looked at
			for (i = 0; HUD.m_kAbilityHUD.TargetingMethod != none && i < Action.AvailableTargets.Length
				&& HUD.m_kAbilityHUD.TargetingMethod.GetTargetedObjectID() != TargetRef.ObjectID; i++)
			{
				HUD.m_kAbilityHUD.TargetingMethod.DirectSetTarget(i);
			}
		}
	}
	`log("lookshot targeting index=" $ Index @ "raised=" $ class'CoopHarness'.static.BoolStr(HUD != none && HUD.IsMenuRaised())
		@ "input=" $ PC.GetInputState(),, 'CoopShared');
	LookPhase = 1;
	StartWait('LookShot', 30.0f);
	LookAt = WaitLeft - LOOK_STEP_SECONDS;
}

// @pathmove, at once: the path of the selected soldier and the 3D cursor held on its end.
function StartPathMove(int Tiles)
{
	local CoopTacticalController TC;
	local XComGameState_Unit Unit;
	local XGUnit Vis;
	local array<TTile> Path;

	PathPhase = 0;
	TC = CoopTacticalController(GetALocalPlayerController());
	Unit = (TC != none) ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TC.ControllingUnit.ObjectID)) : none;
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Vis != none)
	{
		class'CoopContentTests'.static.PathOfLength(Unit, Vis, Tiles, Path);
	}
	if (Path.Length < 2)
	{
		`log("pathmove failed: selected unit=" $ ((Unit != none) ? Unit.ObjectID : 0) @ "path=" $ Path.Length @ CursorState(TC),, 'CoopShared');
		StartWait('PathMove', 0.5f);
		return;
	}
	PathUnit = Unit.ObjectID;
	TC.HoldCursor(`XWORLD.GetPositionFromTileCoordinates(Path[Path.Length - 1]), PATH_HOLD_SECONDS);
	`log("pathmove unit=" $ Unit.ObjectID @ "from" @ class'CoopContentTests'.static.TileStr(Unit.TileLocation) @ "to"
		@ class'CoopContentTests'.static.TileStr(Path[Path.Length - 1]) @ CursorState(TC),, 'CoopShared');
	PathPhase = 1;
	StartWait('PathMove', 30.0f);
	PathAt = WaitLeft - LOOK_STEP_SECONDS;
}

// @pathmove, then: the move button through the machine's input state, as the right mouse button sends it
// (XComTacticalInput.ActiveUnit_Moving.RMouse: the release confirms the path), and what came of it. True once done.
function bool PathStep()
{
	local CoopTacticalController TC;
	local XComTacticalInput TacInput;
	local bool bKept;

	if (PathPhase == 0)
	{
		return true;
	}
	if (WaitLeft > PathAt)
	{
		return false;
	}
	TC = CoopTacticalController(GetALocalPlayerController());
	if (PathPhase == 1)
	{
		PathFrames = class'CoopSharedTurn'.static.Frames();
		`log("pathmove press unit=" $ PathUnit @ CursorState(TC),, 'CoopShared');
		TacInput = XComTacticalInput(TC.PlayerInput);
		TacInput.RMouse(class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
		TacInput.RMouse(class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		PathPhase = 2;
		PathAt = WaitLeft - LOOK_STEP_SECONDS;
		return false;
	}
	TC.HoldCursor(vect(0, 0, 0), 0);
	bKept = class'CoopSharedTurn'.default.bPending && class'CoopSharedTurn'.default.PendingSource == PathUnit;
	`log("pathmove result unit=" $ PathUnit @ "confirmed=" $ class'CoopHarness'.static.BoolStr(bKept || class'CoopSharedTurn'.static.Frames() > PathFrames)
		@ "kept=" $ class'CoopHarness'.static.BoolStr(bKept) @ "frames before=" $ PathFrames @ "after=" $ class'CoopSharedTurn'.static.Frames(),, 'CoopShared');
	return true;
}

// What the player sees of a move: the input state, the path cursor (the pathing pawn: its ribbon and puck), the 3D
// cursor, and the tiles of the path the pathing pawn holds (none while it is hidden).
static function string CursorState(XComTacticalController TC)
{
	if (TC == none)
	{
		return "input=none";
	}
	return "input=" $ TC.GetInputState()
		@ "pathcursor=" $ ((TC.m_kPathingPawn != none && !TC.m_kPathingPawn.bHidden) ? "shown" : "hidden")
		@ "cursor=" $ ((TC.GetCursor() != none && !TC.GetCursor().bHidden) ? "shown" : "hidden")
		@ "path=" $ ((TC.m_kPathingPawn != none) ? TC.m_kPathingPawn.PathTiles.Length : 0);
}

// @lookshot, then: the hit chance the HUD's reticle shows, and the confirm. True once done.
function bool LookStep()
{
	local XComTacticalController PC;
	local UITacticalHUD HUD;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local bool bFound, bResult, bRaised;
	local int i, TargetIndex;

	if (LookPhase == 0)
	{
		return true;
	}
	if (WaitLeft > LookAt)
	{
		return false;
	}
	PC = XComTacticalController(GetALocalPlayerController());
	HUD = XComPresentationLayer(PC.Pres).GetTacticalHUD();
	bRaised = HUD != none && HUD.IsMenuRaised();
	if (LookPhase == 1)
	{
		`log("lookshot shown unit=" $ LookUnit @ "aim=" $ ((HUD != none) ? string(int(HUD.m_kTargetReticle.m_fAimPercentage * 100.0f + 0.5f)) : "none")
			@ "raised=" $ class'CoopHarness'.static.BoolStr(bRaised)
			@ "targeted=" $ ((bRaised && HUD.m_kAbilityHUD.TargetingMethod != none) ? string(HUD.m_kAbilityHUD.TargetingMethod.GetTargetedObjectID()) : "none"),, 'CoopShared');
		if (!bLookConfirm)
		{
			return true;
		}
		LookFrames = class'CoopSharedTurn'.static.Frames();
		if (bRaised)
		{
			bResult = HUD.m_kAbilityHUD.ConfirmAbility(HUD.m_kAbilityHUD.GetSelectedAction());
			`log("lookshot confirm via=hud returned=" $ class'CoopHarness'.static.BoolStr(bResult),, 'CoopShared');
		}
		else if (`TACTICALRULES.GetGameRulesCache_Unit(class'CoopContentTests'.static.FindUnit("unit:" $ LookUnit).GetReference(), Cache))
		{
			foreach Cache.AvailableActions(Action)
			{
				if (Action.AbilityObjectRef.ObjectID == LookAbility)
				{
					bFound = true;
					break;
				}
			}
			TargetIndex = 0;
			for (i = 0; bFound && i < Action.AvailableTargets.Length; i++)
			{
				if (Action.AvailableTargets[i].PrimaryTarget.ObjectID == LookTarget)
				{
					TargetIndex = i;
				}
			}
			bResult = bFound && class'XComGameStateContext_Ability'.static.ActivateAbility(Action, TargetIndex);
			`log("lookshot confirm via=ability returned=" $ class'CoopHarness'.static.BoolStr(bResult),, 'CoopShared');
		}
		LookPhase = 2;
		LookAt = WaitLeft - LOOK_STEP_SECONDS;
		return false;
	}
	`log("lookshot after confirm: frames before=" $ LookFrames @ "after=" $ class'CoopSharedTurn'.static.Frames()
		@ class'CoopSharedTurn'.static.Describe(),, 'CoopShared');
	return true;
}

defaultproperties
{
	// waits go on while a Chosen's card pauses the game (CoopHarness.CloseChosenReveal)
	bAlwaysTick=true
}
