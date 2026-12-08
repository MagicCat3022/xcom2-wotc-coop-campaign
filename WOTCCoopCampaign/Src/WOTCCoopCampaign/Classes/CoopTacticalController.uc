//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalController.uc
//  PURPOSE: A player can select only their own soldiers (ModClassOverrides on
//           XComTacticalController). Tab cycling (Visualizer_CycleToNextAvailableUnit) tries
//           Visualizer_SelectUnit on each candidate, so gating that one function covers clicks
//           and cycling. Unowned soldiers and non-XCom units are never blocked. A click on a soldier that another
//           player moves shows a toast that names the soldier's player and the player who moves it.
//           Off unless bGateSelection (XComCoopCampaign.ini) and the campaign has a co-op object.
//           Shared turns (CoopSharedTurn): any player selects any soldier, to look; the ruleset's submission gate
//           refuses an action of another player's soldier. Tab cycles only the soldiers this machine's player moves.
//           End Turn marks the player ready, and a watching machine gets the active-unit input to look (LookOnly).
//           A machine that takes the turn gets the active-unit input back for the soldier it kept selected (GiveInputBack).
//           Its input class, CoopTacticalInput, lets the player cancel a kept action.
//---------------------------------------------------------------------------------------
class CoopTacticalController extends XComTacticalController config(CoopCampaign);

var config bool bGateSelection;
var bool bEndingShared;       // EndSharedTurn: the End Turn below is the host's end of a shared XCOM turn

var int HarnessMouseUnit;     // test harness (@clicksoldier): the unit taken as the one under the mouse; 0 = none
var vector HarnessCursor;     // test harness (@hovermove): where HoldCursor keeps the 3D cursor
var float HarnessCursorLeft;  // the seconds it still holds it

const LOAD_MOVIE = "CIN_XP_UI_LogoSpin.bk2";

var string LastLoadState;
var int LoadStateTicks;

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	SetTimer(1.0f, true, nameof(WatchLoadMovie));
}

// A mission is loaded with a hard map change; the strategy layer plays this movie for it
// (XGStrategy.LaunchTacticalBattle: PlaySpecificLoadingMovie + PlayLoadMapMovie). With a network
// connection open the engine does not report it as a loading movie, so CreateTacticalGame waits for it
// forever ("while (IsAnyMoviePlaying() && !IsLoadingMoviePlaying())") and HideLoadingScreen, which only
// handles loading movies, never stops it (seen 2026-11-12 with the game's own ruleset; stopping it lets the
// mission start). Stop it at that point, as HideLoadingScreen would.
function WatchLoadMovie()
{
	local X2TacticalGameRuleset Rules;

	Rules = `TACTICALRULES;
	LogLoadState(Rules);
	if (Rules == none)
	{
		return;
	}
	if (!Rules.IsInState('CreateTacticalGame') && !Rules.IsInState('LoadTacticalGame'))
	{
		ClearTimer(nameof(WatchLoadMovie));    // the mission has started
		return;
	}
	// A guest joins a running mission through LoadTacticalGame, whose begin block ends with the same
	// movie loop; there it comes after the load work, when bProcessingLoad is cleared.
	if (Rules.IsInState('LoadTacticalGame') && Rules.bProcessingLoad)
	{
		return;
	}
	// only once the map is generated and streamed, where CreateTacticalGame waits on the movie: stopping it
	// while the map was still generating crashed the host ("Object is not packaged:
	// XComGameState_EnvironmentDamage None" right after "Finished Map Streaming", test run 2026-11-12)
	if (`PARCELMGR == none || `PARCELMGR.IsGeneratingMap() || !class'XComMapManager'.static.IsStreamingComplete())
	{
		return;
	}
	if (`XCOMNETMANAGER.HasConnections() && class'XComEngine'.static.IsMoviePlaying(LOAD_MOVIE) && !class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		`log("stopping the stuck mission load movie" @ LOAD_MOVIE @ "(network connection open)",, 'CoopTactical');
		class'XComEngine'.static.StopCurrentMovie();
	}
}

// Diagnostic while a mission loads (both copies): the conditions the ruleset's begin block waits on,
// logged when they change and every 10 s, so a stalled load shows what it waits for.
function LogLoadState(X2TacticalGameRuleset Rules)
{
	local string S;
	local XComPresentationLayer TacPres;

	if (Rules == none)
	{
		return;
	}
	TacPres = XComPresentationLayer(Pres);
	S = "state=" $ Rules.GetStateName()
		@ "gen=" $ (`PARCELMGR != none && `PARCELMGR.IsGeneratingMap())
		@ "streamed=" $ class'XComMapManager'.static.IsStreamingComplete()
		@ "uibusy=" $ (TacPres != none && TacPres.UIIsBusy())
		@ "visbusy=" $ Rules.WaitingForVisualizer()
		@ "movie=" $ class'XComEngine'.static.IsAnyMoviePlaying()
		@ "loadmovie=" $ class'XComEngine'.static.IsLoadingMoviePlaying()
		@ "paused=" $ (WorldInfo.Pauser != none)
		@ "frames=" $ `XCOMHISTORY.GetNumGameStates();
	LoadStateTicks++;
	if (S != LastLoadState || LoadStateTicks % 10 == 0)
	{
		`log("load state" @ S,, 'CoopTactical');
		LastLoadState = S;
	}
}

simulated function bool Visualizer_SelectUnit(XComGameState_Unit SelectedUnit)
{
	local int UnitOwner, Controller;
	local XComGameState_AIGroup Group;
	local CoopTacticalRuleset R;

	if (default.bGateSelection && SelectedUnit != none && SelectedUnit.GetTeam() == eTeam_XCom && class'CoopRole'.static.CoopActive()
		&& !class'CoopTactical'.static.SharedTurns())
	{
		UnitOwner = class'CoopOwnership'.static.OwnerOf(SelectedUnit);
		if (UnitOwner != class'CoopOwnership'.const.NO_OWNER)
		{
			// the owner controls the soldier; the host does while that guest is not connected
			Controller = class'CoopRole'.static.ControllerOf(UnitOwner);
		}
		else
		{
			// no owner (a soldier or VIP joining mid-mission, an alien a player mind-controls): the machine that runs
			// its group. Before 2026-11-17 anyone could select it (joinxcom: the guest selected a soldier dropped
			// into the host's group during its own turn).
			Group = SelectedUnit.GetGroupMembership();
			Controller = (Group != none) ? class'CoopTactical'.static.ControllerOfInitiative(Group) : class'XComGameState_CoopCampaign'.const.SLOT_HOST;
		}
		if (Controller != class'CoopRole'.static.LocalSlot())
		{
			`log("select blocked unit=" $ SelectedUnit.ObjectID @ "owner=" $ UnitOwner @ "controller=" $ Controller,, 'CoopTactical');
			// a click (XComTacticalInput.ClickSoldier) selects the unit under the mouse; the visualizer's own
			// selections (a watched move begins) come while it is busy
			if (!class'XComGameStateVisualizationMgr'.static.VisualizerBusy() && UnderMouse(SelectedUnit))
			{
				NotYourSoldier(Controller);
			}
			return false;
		}
	}
	// the same soldier again while this machine holds the player's open targeting through another player's move
	if (SelectedUnit != none && SelectedUnit.ObjectID == ControllingUnit.ObjectID && HoldsPicker())
	{
		return true;
	}
	// A machine that watches a replay takes no selection the visualizer makes (X2Action_MoveBegin selects each XCom
	// soldier whose move it shows). A selection marks every action of the current and pending visualization blocks as
	// one a new unit interrupts (XComGameStateVisualizationMgr.HandleNewUnitSelection); a matinee action so marked
	// plays without its camera, the only thing that advances its matinee, and the visualizer waits for it for good
	// (X2Action_PlayMatinee, X2Action_RevealAIBegin).
	R = CoopTacticalRuleset(`TACTICALRULES);
	if (SelectedUnit != none && R != none && R.ShownFrame() >= 0 && class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
	{
		`log("select skipped while watching: unit=" $ SelectedUnit.ObjectID,, 'CoopTactical');
		return false;
	}
	if (!super.Visualizer_SelectUnit(SelectedUnit))
	{
		return false;
	}
	// a watching machine looks: the game's selection left its input off (SetInputState refuses during a replay)
	if (class'CoopSharedTurn'.default.bLookOnly && class'CoopTactical'.static.SharedTurns())
	{
		SetInputState('ActiveUnit_Moving', true);
	}
	return true;
}

// Shared turns: Tab cycles through the soldiers this machine's player moves that have an action left; a click still
// selects any soldier. Same as the base otherwise.
simulated function bool Visualizer_CycleToNextAvailableUnit(int Direction)
{
	local array<XComGameState_Unit> Own;
	local XComGameState_Unit Unit, Current;
	local int Start, k;

	if (!class'CoopTactical'.static.SharedTurns() || `TUTORIAL != none || (`CHEATMGR != none && `CHEATMGR.bAllowSelectAll))
	{
		return super.Visualizer_CycleToNextAvailableUnit(Direction);
	}
	Current = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ControllingUnit.ObjectID));
	if (Current != none && Current.ReflexActionState == eReflexActionState_SelectAction)
	{
		return false;
	}
	OwnUnitsThatCanAct(Own);
	// from the selected soldier on, or from the first own soldier when another player's is selected
	Start = Own.Find(Current);
	for (k = (Start == INDEX_NONE) ? 0 : 1; k < Own.Length; k++)
	{
		Unit = Own[(Max(Start, 0) + Own.Length + k * Direction) % Own.Length];
		if (Visualizer_SelectUnit(Unit))
		{
			return true;
		}
	}
	return false;
}

// The soldiers this machine's player moves that have an action left, in the squad's order.
function OwnUnitsThatCanAct(out array<XComGameState_Unit> Own)
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;

	Own.Length = 0;
	if (ControllingPlayerVisualizer == none)
	{
		return;
	}
	ControllingPlayerVisualizer.GetUnits(Units,, true);
	foreach Units(Unit)
	{
		if (IsOwn(Unit) && `TACTICALRULES.UnitHasActionsAvailable(Unit))
		{
			Own.AddItem(Unit);
		}
	}
}

static function bool IsOwn(XComGameState_Unit Unit)
{
	return class'CoopSharedTurn'.static.ControllerOfUnit(Unit) == class'CoopRole'.static.LocalSlot();
}

// Shared turns: the game selects the next soldier of the squad that can act once the selected one has no action left
// (X2TacticalGameRuleset.ActionsAvailable), and that soldier may be another player's. This machine's player gets their
// own next soldier that can act instead, as Tab picks it; Before is the selection before the game's.
function KeepOwnSelection(int Before)
{
	local array<XComGameState_Unit> Own;
	local XComGameState_Unit Current;

	Current = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ControllingUnit.ObjectID));
	if (Current == none || ControllingUnit.ObjectID == Before || IsOwn(Current))
	{
		return;
	}
	OwnUnitsThatCanAct(Own);
	if (Own.Length > 0 && Visualizer_SelectUnit(Own[0]))
	{
		`log("selection: own soldier" @ Own[0].ObjectID @ "instead of player" @ class'CoopSharedTurn'.static.ControllerOfUnit(Current)
			$ "'s soldier" @ Current.ObjectID @ "(was" @ Before $ ")",, 'CoopTactical');
	}
}

// Shared turns, at each decision of the unit-actions loop (CoopTacticalRuleset.TurnPhase_UnitActions.ActionsAvailable):
// the player gets the active-unit input (path cursor, path, moves) for the selected soldier. The game gives that input
// only with a selection: XGPlayer.OnUnitActionPhase_ActionsAvailable selects a soldier only when another one is selected,
// and the replay's end asks for the input while its replay still refuses it (XComMPReplayMgr.StopReplay calls
// SetInputState before it clears bInReplay). A shared turn keeps the selection while the machine watches, and the watch
// takes the input (TurnPhase_CoopLeaseOut, LookOnly(false)); the look-only input gives it back only on the shared timer,
// and the replay ends on the first frame its visualizer is idle. So a machine that took the turn back while it still
// showed the other player's action kept its soldier selected with no cursor, no path and no move, until a new selection
// or a cancelled targeting set the input (live game 2026-12-06, the host after its guest's actions; the look-only input
// was still off at 137 of 151 takeovers of the host after a guest's action in the lab runs of Dec 2-6).
// bSquadActs: the decision is the squad's (the unit-actions player is this controller's), not the aliens'.
function GiveInputBack(bool bSquadActs)
{
	local name Before;

	Before = GetInputState();
	if (!InputNeedsGivingBack(Before, GetActiveUnit() != none, bSquadActs))
	{
		return;
	}
	SetInputState('ActiveUnit_Moving');
	`log("input: active-unit input given back at the decision point for soldier" @ ControllingUnit.ObjectID @ "(was" @ Before
		$ ", now" @ GetInputState() $ "): the game gives it only with a new selection, and this soldier stayed selected from watching",, 'CoopShared');
}

// The rule of GiveInputBack: only the input the watch leaves (Multiplayer_Inactive), only with a soldier selected (with
// none the game's own selection gives the input), and only at a decision of the squad (the aliens' turn takes no input).
// A live input stays as it is: the targeting of an ability, a cinematic, and the active-unit input itself, whose re-entry
// would drop the player's waypoints (XComPathingPawn.SetActive).
static function bool InputNeedsGivingBack(name Current, bool bSelected, bool bSquadActs)
{
	return bSelected && bSquadActs && Current == 'Multiplayer_Inactive';
}

// Shared turns, on a machine that watches with the look-only input (CoopSharedTurn.bLookOnly): the targeting's way back
// to the move input goes through. The targeting enters its input without asking (UITacticalHUD_AbilityContainer
// .SetAbilityByIndex), but its cancel and its confirm lower the HUD and then ask (UITacticalHUD.CancelTargetingAction,
// UITacticalHUD_AbilityContainer.ConfirmAbility), and the replay refuses them (bInReplay). The input then stayed in the
// targeting with the HUD lowered: the cursor did not move, Escape opened the pause menu and did not take back a kept
// action, and a machine that took the turn kept that input (lab run 20261207-223044-test_shared_turn-h1jrdz6o, Bob after
// a confirm the gate refused; run 20261207-225505-test_shared_grenade-prpciwxd, Bob after his kept grenade). Only that
// way back: the replay's end asks too (XComMPReplayMgr.StopReplay), and an open targeting stays open through it.
simulated function SetInputState(name nStateName, optional bool bForce)
{
	local UITacticalHUD HUD;

	HUD = (XComPresentationLayer(Pres) != none) ? XComPresentationLayer(Pres).GetTacticalHUD() : none;
	if (!bForce && nStateName == 'ActiveUnit_Moving' && GetInputState() == 'UsingTargetingMethod' && HUD != none
		&& !HUD.IsMenuRaised() && class'CoopSharedTurn'.default.bLookOnly && class'CoopTactical'.static.SharedTurns()
		&& `REPLAY.bInReplay)
	{
		`log("input: the move input given back to this watching machine as its targeting closed: the replay refuses it,"
			@ "and the input would stay in the targeting with the HUD lowered",, 'CoopShared');
		bForce = true;
	}
	super.SetInputState(nStateName, bForce);
}

// The player has a targeting open: the tactical HUD is raised and the input is the targeting's.
function bool PickerOpen()
{
	local UITacticalHUD HUD;

	HUD = (XComPresentationLayer(Pres) != none) ? XComPresentationLayer(Pres).GetTacticalHUD() : none;
	return HUD != none && HUD.IsMenuRaised() && GetInputState() == 'UsingTargetingMethod';
}

// This watching machine holds the player's open targeting through another player's action (CoopSharedTurn.FramesArrived).
function bool HoldsPicker()
{
	return class'CoopTactical'.static.SharedTurns() && PickerOpen()
		&& CoopTacticalRuleset(`TACTICALRULES) != none && CoopTacticalRuleset(`TACTICALRULES).IsInState('PerformingReplay');
}

// A visualization block ended: the base re-selects the selected soldier and updates the HUD, which ends a targeting
// (XComTacticalController.OnVisualizationIdle). A watching machine that holds the player's targeting through another
// player's move leaves both.
event OnVisualizationIdle()
{
	if (HoldsPicker())
	{
		`log("input: the visualization is idle; the open targeting of soldier" @ ControllingUnit.ObjectID @ "stays (no re-selection)",, 'CoopShared');
		return;
	}
	super.OnVisualizationIdle();
}

// Shared turns, on a machine that watches (CoopSharedTurn.WatcherTick, and the host as the token goes to a guest:
// CoopTacticalRuleset.TurnPhase_CoopLeaseOut): with On, the player selects soldiers and opens abilities and targeting as
// on their own turn; without, the input goes back to watching and targeting closes. On keeps the selected soldier,
// unless it is one of this player's with no action left while another of theirs can act: then that one, as after an
// action in the player's own turn. With no soldier selected (a guest that entered the mission), On selects one of this
// player's soldiers that can act, or any of theirs, or any soldier.
function LookOnly(bool On, optional string Why)
{
	local array<XComGameState_Unit> Own;
	local XComGameState_Unit Unit, Pick;
	local UITacticalHUD HUD;

	if (!On)
	{
		HUD = (XComPresentationLayer(Pres) != none) ? XComPresentationLayer(Pres).GetTacticalHUD() : none;
		if (HUD != none && HUD.IsMenuRaised())
		{
			HUD.CancelTargetingAction();
			`log("input: targeting closed for soldier" @ ControllingUnit.ObjectID $ ": the input goes to watching, and the HUD would stay raised with no aim"
				$ (Why != "" ? " (" $ Why $ ")" : ""),, 'CoopShared');
		}
		SetInputState('Multiplayer_Inactive', true);
		return;
	}
	if (PickerOpen())
	{
		// the player's open targeting stays: a selection or the move input would end it under the raised HUD
		`log("input: the open targeting of soldier" @ ControllingUnit.ObjectID @ "stays as this watching machine shows the newest frame",, 'CoopShared');
		return;
	}
	OwnUnitsThatCanAct(Own);
	Pick = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ControllingUnit.ObjectID));
	if (Pick == none || !Pick.IsAlive() || Pick.GetTeam() != eTeam_XCom
		|| (IsOwn(Pick) && Own.Length > 0 && Own.Find(Pick) == INDEX_NONE))
	{
		Pick = (Own.Length > 0) ? Own[0] : none;
	}
	if (Pick == none)
	{
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (Unit.GetTeam() == eTeam_XCom && Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.IsSoldier()
				&& (Pick == none || IsOwn(Unit)))
			{
				Pick = Unit;
				if (IsOwn(Unit))
				{
					break;
				}
			}
		}
	}
	if (Pick != none && (ControllingUnitVisualizer == none || Pick.ObjectID != ControllingUnit.ObjectID))
	{
		Visualizer_SelectUnit(Pick);
	}
	SetInputState('ActiveUnit_Moving', true);
}

// Shared turns: End Turn marks this player ready; the host ends the XCOM turn once every player is (EndSharedTurn).
simulated function bool PerformEndTurn(EPlayerEndTurnType eEndTurnType)
{
	if (eEndTurnType == ePlayerEndTurnType_PlayerInput && !bEndingShared && class'CoopTactical'.static.SharedTurns())
	{
		PlaySound(SoundCue'SoundUI.PositiveUISelctionCue', true, true);
		class'CoopSharedTurn'.static.PressReady();
		return true;
	}
	return super.PerformEndTurn(eEndTurnType);
}

// Host, CoopSharedTurn: every player is ready; the XCOM turn ends as the End Turn button ends a single-player turn.
function EndSharedTurn()
{
	bEndingShared = true;
	PerformEndTurn(ePlayerEndTurnType_PlayerInput);
	bEndingShared = false;
}

// Shared turns: the gate may keep a move for later or refuse it (CoopSharedTurn.MayCommit). Only a move that runs marks
// its soldier as moving, because only the move's visualization (X2Action_MoveEnd) clears the mark: a kept or refused
// move that set it would lock the soldier. Same as the base otherwise.
simulated function bool PerformPath(XGUnit kUnit, optional bool bUserCreated = false)
{
	if (!class'CoopTactical'.static.SharedTurns() || CoopTacticalRuleset(`TACTICALRULES) == none)
	{
		return super.PerformPath(kUnit, bUserCreated);
	}
	if (kUnit.m_bIsMoving || (`TUTORIAL != none && !`TUTORIAL.IsInState('WaitForPlayerInput')) || m_kPathingPawn.PathTiles.Length <= 1)
	{
		return false;
	}
	return SharedMove(kUnit, m_kPathingPawn.PathTiles, bUserCreated);
}

// A shared turn's move of kUnit along Path (PerformPath; the harness's @clickmove). False when the gate refused it; a
// kept move counts as confirmed.
function bool SharedMove(XGUnit kUnit, array<TTile> Path, bool bUserCreated)
{
	local CoopTacticalRuleset R;
	local int Stops;

	R = CoopTacticalRuleset(`TACTICALRULES);
	Stops = R.GateStops;
	GameStateMoveUnitSingle(kUnit, Path, bUserCreated, LatentSubmitGameStateContextCallback);
	if (R.GateStops != Stops && !(class'CoopSharedTurn'.default.bPending && class'CoopSharedTurn'.default.PendingSource == kUnit.ObjectID))
	{
		return false;
	}
	m_kPathingPawn.ClearAllWaypoints();
	m_kPathingPawn.ShowConfirmPuckAndHide();
	if (R.GateStops == Stops)
	{
		kUnit.m_bIsMoving = true;
	}
	return true;
}

// Test harness (@hovermove, @hoverunit): the 3D cursor stays at Spot for Seconds. The mouse's pick moves it every frame
// (XComTacticalInput.Mouse_CheckForPathing); this puts it back before any other actor ticks. Seconds 0 releases it.
function HoldCursor(vector Spot, float Seconds)
{
	HarnessCursor = Spot;
	HarnessCursorLeft = Seconds;
}

event PlayerTick(float DeltaTime)
{
	super.PlayerTick(DeltaTime);
	if (HarnessCursorLeft > 0 && GetCursor() != none)
	{
		HarnessCursorLeft -= DeltaTime;
		GetCursor().CursorSetLocation(HarnessCursor, true, false);
	}
}

// The unit is the one the mouse points at (the HUD's pick, which a click on a soldier selects).
simulated function bool UnderMouse(XComGameState_Unit Unit)
{
	local XComUnitPawnNativeBase MousePawn;

	if (HarnessMouseUnit != 0)
	{
		return HarnessMouseUnit == Unit.ObjectID;
	}
	MousePawn = XComHUD(myHUD) != none ? XComUnitPawnNativeBase(XComHUD(myHUD).CachedMouseInteractionInterface) : none;
	return MousePawn != none && MousePawn.GetGameUnit() != none && MousePawn.GetGameUnit().ObjectID == Unit.ObjectID;
}

// A toast for a click on a soldier that player Mover moves: "Ann moves this soldier on their turn". It answers the
// click, so it shows at once (CoopToastPanel.ShowNow), and not again while it shows, so repeated clicks show it once.
static function NotYourSoldier(int Mover)
{
	class'CoopToastPanel'.static.ShowNow(class'CoopRoster'.static.ShortName(Mover) @ "moves this soldier on their turn");
}

// A dropped connection in a co-op mission is planned (the host builds missions and loads saves without one) and
// CoopLink reconnects by itself. The game's PvP handling must not run: it queues the "Opponent left" notice and
// starts an asynchronous PingMCP whose completion delegate points at this controller. The guest leaves the
// mission map at once, the controller is destroyed, and when the ping completes on the main menu the engine
// asserts ("Failed to find function None in XComMCP", UnObj.cpp:2456; runs midsave-20261113-114920,
// saveload-20261113-143352, midsave-20261113-144001). A race, so it hit only some runs.
simulated function LostConnection(EQuitReason Reason)
{
	if (class'CoopRole'.static.CoopActive())
	{
		`log("co-op: skipped the game's multiplayer lost-connection handling, reason=" $ Reason,, 'CoopTactical');
		return;
	}
	super.LostConnection(Reason);
}

auto state PlayerWaiting
{
	simulated function LostConnection(EQuitReason Reason)
	{
		if (class'CoopRole'.static.CoopActive())
		{
			`log("co-op: skipped the game's multiplayer lost-connection handling (waiting), reason=" $ Reason,, 'CoopTactical');
			return;
		}
		super.LostConnection(Reason);
	}
}

// The kismet's Transfer To New Mission calls this from its visualization (X2Action_TransferToNewMission), on the
// machine that plays the turn and on every machine that watches its frames. Only the host builds the next map: it
// closes the connection for that build (X2DownloadableContentInfo_WOTCCoopCampaign.ModifyTacticalTransferStartState),
// and the guests leave for the main menu and load the new map from there, as for a mission launched on the Avenger.
// A watching machine leaves the transfer to the machine that plays the turn; a guest that plays it hands it to the
// host with the turn's frames (CoopTacticalRuleset.GuestTransfer).
exec function TransferToNewMission(string MissionType, array<StateObjectReference> ForcedCapturedSoldiers, array<StateObjectReference> ForcedEvacSoldiers)
{
	local CoopTacticalRuleset Rules;

	Rules = CoopTacticalRuleset(`TACTICALRULES);
	if (class'CoopRole'.static.CoopActive() && Rules != none)
	{
		if (Rules.IsInState('PerformingReplay'))
		{
			`log("transfer to" @ MissionType @ "seen while watching: the machine that plays the turn moves the mission on",, 'CoopTactical');
			return;
		}
		if (class'CoopRole'.static.IsGuest())
		{
			if (Rules.HandoffActive())
			{
				Rules.GuestTransfer(MissionType, ForcedCapturedSoldiers, ForcedEvacSoldiers);
			}
			else
			{
				`log("transfer to" @ MissionType @ "left to the host (no connection)",, 'CoopTactical');
			}
			return;
		}
	}
	HostTransfer(MissionType, ForcedCapturedSoldiers, ForcedEvacSoldiers);
}

// The game's transfer, on the host or in a game without co-op. CoopTacticalRuleset.EndReplay runs it for a transfer
// on a guest's turn.
function HostTransfer(string MissionType, array<StateObjectReference> ForcedCapturedSoldiers, array<StateObjectReference> ForcedEvacSoldiers)
{
	`log("transfer to" @ MissionType @ "frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopTactical');
	super.TransferToNewMission(MissionType, ForcedCapturedSoldiers, ForcedEvacSoldiers);
}

// Console command, bound to Alt + left click (Config/XComInput.ini): mark the tile under the 3D cursor for the
// other players, at the tile's centre.
// The tile under the mouse, picked as the game's own cursor picks it (XComTacticalHUD.GetMousePickActor): along the
// HUD's mouse ray (XComHUD keeps it every frame), skipping geometry the cursor ignores, walls and anything outside
// the level, and taking the first hit at or below the floor the game shows (the 3D cursor's requested floor; the
// floors above are cut away on screen). The 3D cursor itself stops following the mouse while another player plays
// (two PCs 2026-11-18: every ping of the watching host landed on one tile), and a plain first hit landed on
// cut-away roofs (the pings sat at the top of the map).
exec function CoopPing()
{
	local XComHUD MouseHUD;
	local XCom3DCursor Cursor;
	local XComLevelVolume LevelVolume;
	local Actor HitActor;
	local XComLevelActor LevelActor;
	local XComFracLevelActor FracActor;
	local TraceHitInfo HitInfo;
	local vector HitLocation, HitNormal, RayStart, BestLocation;
	local int HitFloor, BestFloor, Hits, NotPickable, Ignored, Walls, Outside;
	local bool bHaveBest;
	local TTile Tile;
	local string From;

	MouseHUD = XComHUD(myHUD);
	Cursor = GetCursor();
	LevelVolume = `LEVEL != none ? `LEVEL.LevelVolume : none;
	if (MouseHUD != none && Cursor != none && LevelVolume != none && VSize(MouseHUD.CachedMouseWorldDirection) > 0)
	{
		RayStart = MouseHUD.CachedMouseWorldOrigin;
		foreach TraceActors(class'Actor', HitActor, HitLocation, HitNormal, RayStart + MouseHUD.CachedMouseWorldDirection * 165536.f,
			RayStart, vect(0,0,0), HitInfo)
		{
			Hits++;
			if (IMouseInteractionInterface(HitActor) == none || XComUnitPawn(HitActor) != none)
			{
				NotPickable++;
				continue;
			}
			if (XComInteractiveLevelActor(HitActor) == none)
			{
				LevelActor = XComLevelActor(HitActor);
				FracActor = XComFracLevelActor(HitActor);
				if ((LevelActor != none && LevelActor.bIgnoreFor3DCursorCollision) || (FracActor != none && FracActor.bIgnoreFor3DCursorCollision))
				{
					Ignored++;
					continue;
				}
				if ((vect(0, 0, 1) dot HitNormal) < 0.2)    // a wall (XComTacticalHUD.MAXIMUM_PICK_SLOPE_COEFFICIENT)
				{
					Walls++;
					continue;
				}
			}
			if (!LevelVolume.ContainsPoint(HitLocation))
			{
				Outside++;
				continue;
			}
			HitFloor = Cursor.WorldZToFloor(HitLocation);
			if (HitFloor == Cursor.m_iRequestedFloor)
			{
				HitFloor = Cursor.WorldZToFloor(HitLocation + vect(0,0,16));
			}
			// the first hit, then a lower one while the best is above the shown floor
			if (!bHaveBest || (BestFloor > Cursor.m_iRequestedFloor && HitFloor < BestFloor))
			{
				bHaveBest = true;
				BestLocation = HitLocation;
				BestFloor = HitFloor;
				From = "mouse (" $ HitActor.Class.Name $ ", floor " $ HitFloor $ " of shown " $ Cursor.m_iRequestedFloor $ ")";
			}
		}
	}
	if (!bHaveBest && Cursor != none)
	{
		BestLocation = Cursor.Location;
		From = "cursor (mouse ray: " $ Hits @ "hits, not pickable" @ NotPickable $ ", ignored" @ Ignored $ ", walls" @ Walls
			$ ", outside the level" @ Outside $ ")";
		bHaveBest = true;
	}
	if (!bHaveBest)
	{
		`log("ping: no mouse hit and no cursor",, 'CoopPing');
		return;
	}
	Tile = `XWORLD.GetTileCoordinatesFromPosition(BestLocation);
	`log("ping from the" @ From @ "at tile" @ Tile.X $ "," $ Tile.Y $ "," $ Tile.Z,, 'CoopPing');
	class'CoopPing'.static.SendPing(`XWORLD.GetPositionFromTileCoordinates(Tile));
}

// Console command: "CoopChat" opens the chat window's input row (the key H); "CoopChat some text" sends the text directly.
exec function CoopChat(optional string Text)
{
	if (Text == "")
	{
		class'CoopChat'.static.Open();
	}
	else
	{
		class'CoopChat'.static.Say(Text);
	}
}

defaultproperties
{
	InputClass=class'CoopTacticalInput'    // Escape and a right-click cancel a shared turn's kept action
}
