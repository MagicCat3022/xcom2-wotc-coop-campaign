//---------------------------------------------------------------------------------------
//  FILE:    CoopEditGate.uc
//  PURPOSE: Ties the baton to the screens where a player changes the campaign
//           (EditScreens in XComCoopCampaign.ini: research, building, armory, Geoscape...).
//           Opening such a screen without the baton requests it and covers the screen with
//           a "waiting for partner" dialog until the grant arrives; Cancel closes the
//           screen. The holder does not hand the baton over while one of its own edit
//           screens is open: the request waits until the last one closes.
//           A guest's screen of one of its own soldiers makes a soldier request (CoopSession.REQUEST_SOLDIER): the
//           holder hands control over at once unless that stops its scan or its edit screen holds control; then its
//           player answers, as for any other guest's request.
//           The host's mission launch holds the baton the same way, from its mission screen to
//           the mission (HostLaunching), and so does a flight of the Avenger until it lands (AvengerFlying):
//           the flights of the Avenger and the Skyranger run only on the holder's clock (CoopGeoWatch).
//           A Geoscape action that flies the Avenger, starts a scan or launches a mission is an edit too: without the
//           baton it waits for the baton behind the same dialog, then runs (HoldGeoAction, RunGeoAction). So do the
//           alerts whose buttons fly the Avenger, pay for a region's contact or radio relay, or start a UFO's chase
//           (EditAlerts).
//---------------------------------------------------------------------------------------
class CoopEditGate extends UIScreenListener config(CoopCampaign);

var config array<name> EditScreens;
var config array<name> ViewScreens;   // exact classes a player may open to look without the baton (the barracks)
var config array<name> EditAlerts;    // UIAlert.eAlertName of the alerts that are edit screens

var localized string m_strWaitTitle;
var localized string m_strWaitText;
var localized string m_strCancel;

// the Geoscape action that waits for the baton (HoldGeoAction): 'Select', 'Press' or 'Contact' (EntityID: the site),
// 'Launch' (EntityID: the mission) or 'Scan'
var config name PendingGeoAction;
var config int PendingGeoEntity;

static function bool IsEditScreen(UIScreen Screen)
{
	local name ClassName;

	// follow mode's screens are read-only copies of the screens of the player with control
	if (class'CoopFollow'.static.IsMirrored(Screen))
	{
		return false;
	}
	// a guest's own Squad Select changes nothing itself: its soldiers' loadout changes go to the host (CoopSquadEdit)
	if (CoopGuestSquadSelect(Screen) != none)
	{
		return false;
	}
	// a guest's post-mission screens show the host's campaign read-only (CoopDebrief): the loot is a UIInventory
	if (class'CoopDebrief'.static.IsGuestScreen(Screen))
	{
		return false;
	}
	// looking is free: the barracks list, the memorial, a soldier's Armory overview (two-PC play test 2026-11-19:
	// "players should be able to view the barracks without being the one in control")
	if (default.ViewScreens.Find(Screen.Class.Name) != INDEX_NONE)
	{
		return false;
	}
	// the Geoscape is open to everyone: only the holder's clock runs, the others watch it (CoopGeoWatch). As an edit
	// screen it held the baton back: a host on the Geoscape that answered "hand it over" never handed it over
	// (controltest 2026-11-19), and a host sits on the Geoscape most of the time.
	if (Screen.IsA('UIStrategyMap'))
	{
		return false;
	}
	// a mission's screens on the host: its launch starts and ends there (HostLaunching). A guest only looks at them:
	// the host launches every mission (CoopGuestRights)
	if (IsMissionScreen(Screen))
	{
		return class'CoopRole'.static.IsHost();
	}
	// the alerts whose buttons fly the Avenger (a point of interest's or resource cache's "fly there", the return to
	// Resistance HQ...), pay for a contact or relay, or start a UFO's chase: their callback runs on this machine
	if (UIAlert(Screen) != none && default.EditAlerts.Find(UIAlert(Screen).eAlertName) != INDEX_NONE)
	{
		return true;
	}
	foreach default.EditScreens(ClassName)
	{
		if (Screen.IsA(ClassName))
		{
			return true;
		}
	}
	return false;
}

// True while an edit screen other than Ignore is on the local screen stack, while the host's launch is under way, or
// while the Avenger flies.
static function bool IsEditing(optional UIScreen Ignore)
{
	local UIScreen Screen;

	if (`SCREENSTACK == none)
	{
		return false;
	}
	foreach `SCREENSTACK.Screens(Screen)
	{
		if (Screen != Ignore && IsEditScreen(Screen))
		{
			return true;
		}
	}
	return HostLaunching() || AvengerFlying();
}

// The mission screens (UIMission_GOps, UIMission_Council...), the UFO attack's mission popup and the Skyranger's
// arrival at the mission.
static function bool IsMissionScreen(UIScreen Screen)
{
	return Screen.IsA('UIMission') || Screen.IsA('UIUFOAttack') || Screen.IsA('UISkyrangerArrives');
}

// True on the host from its mission screen's Launch button until the mission's map loads: the Avenger flies to the
// mission's region (CrossContinentMission), the squad boards, the Skyranger flies to the mission (SelectedDestination).
// Cancelling sends the Skyranger home, which makes the Avenger the destination again.
static function bool HostLaunching()
{
	local XComGameState_HeadquartersXCom XComHQ;

	if (!class'CoopRole'.static.IsHost() || XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return false;
	}
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	return XComHQ != none && (XComHQ.CrossContinentMission.ObjectID != 0
		|| XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.SelectedDestination.ObjectID)) != none);
}

// True while the Avenger flies. Its flight runs on the holder's clock and ends with its landing there: a handover in
// flight leaves the old holder's map in flight mode, which only the landing on its own clock ends
// (XComGameState_HeadquartersXCom.OnLanded).
static function bool AvengerFlying()
{
	local XComGameState_HeadquartersXCom XComHQ;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return false;
	}
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	return XComHQ != none && XComHQ.IsCurrentlyInFlight();
}

// A Geoscape action of the player without the baton: picking a site as the Avenger's destination ('Select', from
// CoopScanButton, CoopMissionIcon and HoldSiteClick), the controller's A button on a site's map item ('Press', from
// HoldPress), a region's Make Contact button ('Contact', from CoopMapItemRegion), starting a scan ('Scan', from
// CoopStrategyRuleset) or a mission screen's Launch button with the host rules off ('Launch', from CoopGuestRights).
// Each runs the Geoscape's clock, which only the holder runs (CoopGeoWatch), or changes the campaign. Returns true
// when the action waits: the baton is requested as for an edit screen, and RunGeoAction runs the action once it
// arrives.
static function bool HoldGeoAction(name Action, optional int EntityID)
{
	local CoopEditGate Gate;
	local bool bForce;

	if (!class'CoopSession'.static.IsConnected() || class'CoopSession'.default.bHasBaton || `HQPRES == none
		|| XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return false;
	}
	default.PendingGeoAction = Action;
	default.PendingGeoEntity = EntityID;
	class'CoopSession'.default.WaitingScreenClass = '';
	bForce = class'CoopRole'.static.IsHost();
	`log("geoscape action" @ Action @ EntityID @ "without baton:" @ (bForce ? "taking it" : "asking"),, 'CoopCampaign');
	class'CoopSession'.static.RequestBaton(bForce);
	if (`HQPRES.StrategyMap2D != none && !`HQPRES.IsInState('State_ProgressDialog'))
	{
		Gate = new class'CoopEditGate';
		Gate.ShowWaitDialog(`HQPRES.StrategyMap2D, bForce);
	}
	return true;
}

// The controller's A button on the selected map item of a scan site (CoopMapItemPOI, CoopMapItemBlackMarket,
// CoopMapItemResourceCache, CoopMapItemResistanceHQ, CoopMapItemRegion): the item picks the site as the Avenger's
// destination, starts its scan or opens its contact or relay alert (the items' OnUnrealCommand). The Geoscape screen
// takes no input in flight mode, so a press reaches the item only outside it (UIStrategyMap.OnUnrealCommand).
static function bool HoldPress(UIStrategyMapItem MapItem, int Cmd, int Arg)
{
	return Cmd == class'UIUtilities_Input'.const.FXS_BUTTON_A && MapItem.CheckInputIsReleaseOrDirectionRepeat(Cmd, Arg)
		&& HoldGeoAction('Press', MapItem.GeoscapeEntityRef.ObjectID);
}

// A click on a map item's mesh on the Geoscape (CoopMapItem3D, CoopMapItemAnim3D) or on a region's label
// (CoopMapItemRegion). On a scan site the map item picks the site as the Avenger's destination when the map takes
// the click (UIStrategyMapItem.OnMouseEvent); a mission's click opens its mission screen, which IsEditScreen gates.
static function bool HoldSiteClick(UIStrategyMapItem MapItem, int Cmd)
{
	local UIStrategyMap Map;

	if (Cmd != class'UIUtilities_Input'.const.FXS_L_MOUSE_UP || MapItem == none || `HQPRES == none
		|| XComGameState_ScanningSite(`XCOMHISTORY.GetGameStateForObjectID(MapItem.GeoscapeEntityRef.ObjectID)) == none)
	{
		return false;
	}
	Map = `HQPRES.StrategyMap2D;
	if (Map == none || Map.m_eUIState == eSMS_Flight || `SCREENSTACK.GetCurrentScreen() != Map)
	{
		return false;
	}
	return HoldGeoAction('Select', MapItem.GeoscapeEntityRef.ObjectID);
}

// CoopGeoWatch.GuestTick, ten times a second while this player holds the baton: the Geoscape action that waited
// for it runs as soon as the map takes a click again, a launch once its mission screen is on top again. A closed
// Geoscape or mission screen drops it.
static function RunGeoAction()
{
	local XComGameState_GeoscapeEntity Entity;
	local UIStrategyMap Map;
	local UIMission Mission;
	local name Action;

	if (default.PendingGeoAction == '' || !class'CoopSession'.default.bHasBaton)
	{
		return;
	}
	if (!class'CoopSession'.static.IsConnected() || `HQGAME == none || !class'CoopGeoWatch'.static.GeoscapeOpen())
	{
		`log("geoscape action" @ default.PendingGeoAction @ "dropped: the Geoscape closed",, 'CoopCampaign');
		default.PendingGeoAction = '';
		return;
	}
	if (default.PendingGeoAction == 'Launch')
	{
		Mission = UIMission(`SCREENSTACK.GetFirstInstanceOf(class'UIMission'));
		if (Mission == none || Mission.MissionRef.ObjectID != default.PendingGeoEntity)
		{
			`log("geoscape action Launch dropped: the mission screen closed",, 'CoopCampaign');
			default.PendingGeoAction = '';
			return;
		}
		if (`SCREENSTACK.GetCurrentScreen() != Mission)
		{
			return;
		}
	}
	else if (`SCREENSTACK.GetCurrentScreen() != `HQPRES.StrategyMap2D || `HQPRES.StrategyMap2D.m_eUIState == eSMS_Flight)
	{
		return;
	}
	Action = default.PendingGeoAction;
	default.PendingGeoAction = '';
	`log("geoscape action" @ Action @ default.PendingGeoEntity @ "runs with the baton",, 'CoopCampaign');
	if (Action == 'Launch')
	{
		Mission.OnLaunchClicked(none);
		return;
	}
	if (Action == 'Scan')
	{
		if (!`GAME.GetGeoscape().IsScanning())
		{
			// the click passed the time-sensitive mission check before its frame was held (ToggleScan)
			`HQPRES.StrategyMap2D.ToggleScan(true);
		}
		return;
	}
	Entity = XComGameState_GeoscapeEntity(`XCOMHISTORY.GetGameStateForObjectID(default.PendingGeoEntity));
	if (Entity == none)
	{
		return;
	}
	if (Action == 'Press')
	{
		// the A button again, on the map item it was pressed on
		Map = `HQPRES.StrategyMap2D;
		Map.SetSelectedMapItem(Map.GetMapItem(Entity));
		Map.OnUnrealCommand(class'UIUtilities_Input'.const.FXS_BUTTON_A, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		return;
	}
	if (Action == 'Contact')
	{
		`HQPRES.UIMakeContact(XComGameState_WorldRegion(Entity));
		return;
	}
	Entity.AttemptSelectionCheckInterruption();
}

// Answers the partner's request that waited for this holder's edit screens, launch and flight.
static function ReleaseDeferred(string Why, optional UIScreen Closing)
{
	// the history is locked while a mission's start state is built (ConfirmMission went on to the mission)
	if (!class'CoopSession'.default.bGrantRequested || !class'CoopSession'.default.bHasBaton || IsEditing(Closing)
		|| `XCOMHISTORY.GetStartState() != none)
	{
		return;
	}
	`log(Why $ ", handing over the requested baton",, 'CoopCampaign');
	class'CoopSession'.static.GrantBaton(class'CoopSession'.default.RequestFromSlot, class'CoopSession'.default.RequestKind,
		class'CoopSession'.default.RequestSoldier, class'CoopSession'.default.RequestWork);
}

event OnInit(UIScreen Screen)
{
	local XComGameState_Unit Unit;
	local bool bForce;

	if (!IsEditScreen(Screen) || !class'CoopSession'.static.IsConnected() || class'CoopSession'.default.bHasBaton)
	{
		return;
	}
	// a guest may not use this screen at all (CoopGuestRights closes it): do not ask for the baton
	if (class'CoopGuestRights'.static.Refusal(Screen) != "")
	{
		return;
	}
	// a guest's own loadout or promotion screen above its own Squad Select sends its changes to the host
	// (CoopSquadEdit); its other edit screens ask for control
	if (class'CoopSquadEdit'.static.Relaying() && class'CoopSquadEdit'.static.RelaysScreen(Screen))
	{
		`log("edit screen" @ Screen.Class.Name @ "opened in the guest's Squad Select: its changes go to the host",, 'CoopSquad');
		return;
	}
	`log("edit screen" @ Screen.Class.Name @ "opened without baton",, 'CoopCampaign');
	class'CoopSession'.default.WaitingScreenClass = Screen.Class.Name;
	// the host takes it back; a guest's screen of its own soldier is a soldier request; for anything else a guest asks
	// and the holder answers
	bForce = class'CoopRole'.static.IsHost();
	Unit = bForce ? none : class'CoopGuestRights'.static.SoldierOf(Screen);
	if (Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) == class'CoopRole'.static.LocalSlot())
	{
		class'CoopSession'.static.RequestBaton(false, Unit.ObjectID, class'CoopActivity'.static.WorkCode(Screen));
	}
	else
	{
		class'CoopSession'.static.RequestBaton(bForce);
	}
	ShowWaitDialog(Screen, bForce);
}

event OnRemoved(UIScreen Screen)
{
	if (!IsEditScreen(Screen))
	{
		return;
	}
	if (class'CoopSession'.default.WaitingScreenClass == Screen.Class.Name)
	{
		class'CoopSession'.default.WaitingScreenClass = '';
	}
	if (IsMissionScreen(Screen))
	{
		// a mission screen's Launch button closes the screen before it starts the launch: decide once the click has run
		class'CoopDeferredGrant'.static.Schedule();
		return;
	}
	ReleaseDeferred("last edit screen closed", Screen);
}

function ShowWaitDialog(UIScreen Screen, optional bool bForce)
{
	local TProgressDialogData Data;

	Data.strTitle = Repl(default.m_strWaitTitle, "%NAME", class'CoopBatonPanel'.static.HolderName());
	Data.strDescription = Repl(default.m_strWaitText, "%NAME", class'CoopBatonPanel'.static.HolderName());
	if (!bForce)
	{
		Data.strDescription = "Asked" @ class'CoopBatonPanel'.static.HolderName() @ "for command. Waiting for the answer...";
	}
	Data.strAbortButtonText = default.m_strCancel;
	Data.fnCallback = OnWaitCancelled;
	Screen.Movie.Pres.UIProgressDialog(Data);
}

// Called by CoopSession once the baton arrives.
static function CloseWaitDialog()
{
	if (`PRESBASE != none && `PRESBASE.IsInState('State_ProgressDialog'))
	{
		`PRESBASE.UICloseProgressDialog();
	}
}

// CoopSession: the holder answered "CoopBatonDeferred". The wait dialog says what the holder does (Doing,
// CoopActivity.LocalText) and that control comes once the holder's screen closes. The host's dialog over Squad Select
// while a guest has control lent keeps its own text (CoopSquadLend).
static function HolderBusyWith(string Doing)
{
	local UIProgressDialogue Dialog;
	local string Name;

	if (`SCREENSTACK == none || class'CoopSquadLend'.static.Lending())
	{
		return;
	}
	Dialog = UIProgressDialogue(`SCREENSTACK.GetFirstInstanceOf(class'UIProgressDialogue'));
	if (Dialog == none)
	{
		return;
	}
	Name = class'CoopBatonPanel'.static.HolderName();
	Dialog.UpdateData(Repl(default.m_strWaitTitle, "%NAME", Name),
		(Doing != "" ? Name $ ":" @ Doing $ ". " : "") $ "Command comes to you when" @ Name @ "closes the screen.");
	`log("wait dialog: the holder's screen holds control" $ (Doing != "" ? " (" $ Doing $ ")" : ""),, 'CoopCampaign');
}

// CoopSession: the holder said no or answers another player's request first, or the host took control. Close the waiting
// dialog and the screen that asked, and say why.
static function RequestDenied(string Why)
{
	local UIScreen Screen;

	default.PendingGeoAction = '';
	CloseWaitDialog();
	class'CoopRoster'.static.Toast(Why);
	if (`SCREENSTACK == none)
	{
		return;
	}
	foreach `SCREENSTACK.Screens(Screen)
	{
		if (Screen.Class.Name == class'CoopSession'.default.WaitingScreenClass)
		{
			Screen.CloseScreen();
			return;
		}
	}
}

// The dialog pops itself before this runs; leave the edit screen too.
function OnWaitCancelled()
{
	local UIScreen Screen;

	`log("waiting for baton cancelled, closing" @ class'CoopSession'.default.WaitingScreenClass,, 'CoopCampaign');
	default.PendingGeoAction = '';
	foreach `SCREENSTACK.Screens(Screen)
	{
		if (Screen.Class.Name == class'CoopSession'.default.WaitingScreenClass)
		{
			Screen.CloseScreen();
			return;
		}
	}
}

defaultproperties
{
	ScreenClass = none;
}
