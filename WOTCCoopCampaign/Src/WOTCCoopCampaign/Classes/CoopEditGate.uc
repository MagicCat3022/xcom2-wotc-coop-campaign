//---------------------------------------------------------------------------------------
//  FILE:    CoopEditGate.uc
//  PURPOSE: Ties the baton to the screens where a player changes the campaign
//           (EditScreens in XComCoopCampaign.ini: research, building, armory, Geoscape...).
//           Opening such a screen without the baton requests it and covers the screen with
//           a "waiting for partner" dialog until the grant arrives; Cancel closes the
//           screen. The holder does not hand the baton over while one of its own edit
//           screens is open: the request waits until the last one closes.
//           The host's mission launch holds the baton the same way, from its mission screen to
//           the mission (HostLaunching): the flights of the Avenger and the Skyranger run only on
//           the holder's clock (CoopGeoWatch).
//---------------------------------------------------------------------------------------
class CoopEditGate extends UIScreenListener config(CoopCampaign);

var config array<name> EditScreens;
var config array<name> ViewScreens;   // exact classes a player may open to look without the baton (the barracks)

var localized string m_strWaitTitle;
var localized string m_strWaitText;
var localized string m_strCancel;

static function bool IsEditScreen(UIScreen Screen)
{
	local name ClassName;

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
	foreach default.EditScreens(ClassName)
	{
		if (Screen.IsA(ClassName))
		{
			return true;
		}
	}
	return false;
}

// True while an edit screen other than Ignore is on the local screen stack, or while the host's launch is under way.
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
	return HostLaunching();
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

// Answers the partner's request that waited for this holder's edit screens and launch.
static function ReleaseDeferred(string Why, optional UIScreen Closing)
{
	// the history is locked while a mission's start state is built (ConfirmMission went on to the mission)
	if (!class'CoopSession'.default.bGrantRequested || !class'CoopSession'.default.bHasBaton || IsEditing(Closing)
		|| `XCOMHISTORY.GetStartState() != none)
	{
		return;
	}
	`log(Why $ ", handing over the requested baton",, 'CoopCampaign');
	class'CoopSession'.static.GrantBaton();
}

event OnInit(UIScreen Screen)
{
	local bool bForce;

	if (Screen.IsA('UIAvengerHUD'))
	{
		Screen.Spawn(class'CoopBatonPanel', Screen).InitBatonPanel();
		return;
	}
	if (!IsEditScreen(Screen) || !class'CoopSession'.static.IsConnected() || class'CoopSession'.default.bHasBaton)
	{
		return;
	}
	// a guest may not use this screen at all (CoopGuestRights closes it): do not ask for the baton
	if (class'CoopGuestRights'.static.Refusal(Screen) != "")
	{
		return;
	}
	`log("edit screen" @ Screen.Class.Name @ "opened without baton",, 'CoopCampaign');
	class'CoopSession'.default.WaitingScreenClass = Screen.Class.Name;
	// the host takes it back; a guest takes it for its own soldiers (CoopGuestRights closed the others' already);
	// for anything else a guest asks and the holder answers
	bForce = class'CoopRole'.static.IsHost() || UIArmory(Screen) != none;
	class'CoopSession'.static.RequestBaton(bForce);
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

	Data.strTitle = default.m_strWaitTitle;
	Data.strDescription = default.m_strWaitText;
	if (!bForce)
	{
		Data.strDescription = "Asked" @ class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST)
			@ "for control. Waiting for an answer...";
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

// CoopSession: the holder said no. Close the waiting dialog and the screen that asked.
static function RequestDenied()
{
	local UIScreen Screen;

	CloseWaitDialog();
	class'CoopRoster'.static.Toast(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST) @ "kept control");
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
