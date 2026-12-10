//---------------------------------------------------------------------------------------
//  FILE:    CoopSoakSteps.uc
//  PURPOSE: Harness commands for the campaign soak (tests/test_soak.py) and the queued-popup test
//           (tests/test_strategy.py): Geoscape time, a mission to launch, alerts clicked as a player would, and
//           waits for the guest that hold across its reconnects. A wait holds the harness's step list (it sets
//           CoopHarness.WaitKind, as CoopHarness.StartWait does), looks at its state on the tick after its step and
//           every CoopHarness.POLL_SECONDS after that, and goes on with the step list once met, with the harness's
//           own "wait" event. A map change ends a wait here, as it does a harness wait. Result lines use the
//           'CoopSoak' tag. A screen that Flash has not loaded yet (bIsInited) is left to the next look, as
//           CoopGuestClockSteps.PollHoldClock does: its screen listeners see it only at its OnInit.
//---------------------------------------------------------------------------------------
class CoopSoakSteps extends Actor config(CoopHarness);

// host: CoopHarnessNet.LoadedCount at the last @markloaded (config only so the default may be written)
var config int LoadedMark;

var CoopHarness Harness;     // the harness whose step list the wait holds
var name WaitKind;
var int WaitArg;
var float WaitLeft;
var TDateTime GeoStart;      // @geotime: Geoscape clock when the wait started
var float ResendLeft;        // @syncfp: seconds until the fingerprint goes out again
var int AlertsClicked;       // @alerts: alerts clicked since the wait started
var float CinematicSeconds;  // @alerts: seconds a soldier class movie has been on top

const SYNC_RESEND_SECONDS = 5;

static function CoopSoakSteps EnsureSpawned(Actor Spawner)
{
	local CoopSoakSteps Soak;

	foreach Spawner.AllActors(class'CoopSoakSteps', Soak)
	{
		return Soak;
	}
	return Spawner.Spawn(class'CoopSoakSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local WorldInfo World;
	local CoopSoakSteps Soak;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (Left(Cmd, 8) ~= "geotime ")
	{
		// "@geotime HOURS" (host, on the Avenger): run the Geoscape until its clock is HOURS on, clicking popups
		// away as a player would; then pause it
		EnsureSpawned(World).StartWait('GeoTime', int(Mid(Cmd, 8)), 600);
	}
	else if (Cmd ~= "soakmission")
	{
		// host: a mission to launch (@launch takes the first one the Skyranger flies to); a Guerrilla Op when the
		// Geoscape offers none
		EnsureSpawned(World).EnsureMission();
	}
	else if (Cmd ~= "markloaded")
	{
		// host: guest map loads from here on count for @waitloadedsince
		default.LoadedMark = class'CoopHarnessNet'.default.LoadedCount;
		`log("markloaded loads=" $ default.LoadedMark,, 'CoopSoak');
	}
	else if (Left(Cmd, 16) ~= "waitloadedsince ")
	{
		// "@waitloadedsince N" (host): N guests are connected and none is loading a map, and a guest finished
		// loading a map since @markloaded (the mission it watches, or the Avenger after a mission)
		EnsureSpawned(World).StartWait('Guests', int(Mid(Cmd, 16)), 900);
	}
	else if (Cmd ~= "syncfp")
	{
		// host, barrier: sends its campaign fingerprint every few seconds while a guest is connected and loaded,
		// until a guest's @waitsynced answers with the same fingerprint
		Soak = EnsureSpawned(World);
		class'CoopHarnessNet'.default.PartnerFp = "";
		Soak.ResendLeft = 0;
		Soak.StartWait('SyncFp', 0, 900);
	}
	else if (Cmd ~= "waitsynced")
	{
		// guest, barrier: on the Avenger, waits for the host's @syncfp fingerprint to equal its own, then sends
		// its own back. A map change (the guest leaves for the main menu and reconnects) runs this step again.
		Soak = EnsureSpawned(World);
		Soak.Harness = class'CoopHarness'.static.EnsureSpawned(World);
		Soak.Harness.NextStep--;
		class'CoopHarness'.default.NextStep = Soak.Harness.NextStep;
		class'CoopHarnessNet'.default.PartnerFp = "";
		Soak.StartWait('Synced', 0, 900);
	}
	else if (Left(Cmd, 7) ~= "alerts ")
	{
		// "@alerts N SECONDS": clicks the alerts this copy shows, as a player would, for up to SECONDS. Met once N
		// are clicked; with "all", once one is clicked and none is left queued or on top; with 0, at the end if none
		// was shown.
		Soak = EnsureSpawned(World);
		Soak.AlertsClicked = 0;
		Soak.CinematicSeconds = 0;
		Soak.StartWait('Alerts', Left(Mid(Cmd, 7), 4) ~= "all " ? -1 : int(Mid(Cmd, 7)), float(Mid(Cmd, InStr(Mid(Cmd, 7), " ") + 8)));
	}
	else if (Cmd ~= "popups")
	{
		// the queued popups of this copy's XComHQ, and the soldier class movies seen
		LogPopups();
	}
	else
	{
		return false;
	}
	return true;
}

function StartWait(name Kind, int Arg, float Seconds)
{
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	WaitKind = Kind;
	WaitArg = Arg;
	WaitLeft = Seconds;
	if (Kind == 'GeoTime')
	{
		GeoStart = `GAME.GetGeoscape().m_kDateTime;
		`log("geotime start=" $ class'CoopHarness'.static.DateStr(GeoStart) @ "hours=" $ Arg,, 'CoopSoak');
	}
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	ResendLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

// Ends the wait once it is met or its seconds are up; the last look comes as WaitLeft reaches 0.
function CheckWait()
{
	local bool bMet;

	if (WaitKind == 'GeoTime')
	{
		bMet = PollGeoTime();
	}
	else if (WaitKind == 'Guests')
	{
		bMet = ReadyGuests() >= WaitArg && class'CoopHarnessNet'.default.LoadedCount > default.LoadedMark;
	}
	else if (WaitKind == 'SyncFp')
	{
		bMet = class'CoopHarnessNet'.default.PartnerFp != "" && class'CoopHarnessNet'.default.PartnerFp == class'CoopSession'.static.Fingerprint();
		if (!bMet && ResendLeft <= 0 && ReadyGuests() > 0)
		{
			class'CoopHarnessNet'.static.SendFingerprint();
			ResendLeft = SYNC_RESEND_SECONDS;
		}
	}
	else if (WaitKind == 'Alerts')
	{
		bMet = PollAlerts();
	}
	else if (WaitKind == 'Synced')
	{
		bMet = XComHeadquartersGame(WorldInfo.Game) != none && class'CoopHarnessNet'.default.PartnerFp != ""
			&& class'CoopHarnessNet'.default.PartnerFp == class'CoopSession'.static.Fingerprint();
		if (bMet)
		{
			Harness.NextStep++;
			class'CoopHarness'.default.NextStep = Harness.NextStep;
			class'CoopHarnessNet'.static.SendFingerprint();    // the host's @syncfp waits for this answer
		}
	}
	if (bMet && (WaitKind == 'SyncFp' || WaitKind == 'Synced'))
	{
		class'CoopHarnessNet'.default.PartnerFp = "";
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		if (WaitKind == 'GeoTime')
		{
			`GAME.GetGeoscape().Pause();
			`log("geotime end=" $ class'CoopHarness'.static.DateStr(`GAME.GetGeoscape().m_kDateTime),, 'CoopSoak');
		}
		else if (WaitKind == 'Alerts')
		{
			`log("alerts clicked=" $ AlertsClicked @ "want=" $ (WaitArg < 0 ? "all" : string(WaitArg)),, 'CoopSoak');
		}
		`log("wait" @ WaitKind @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(WaitKind)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		WaitKind = '';
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// Host: connected guests that are not loading a map.
static function int ReadyGuests()
{
	local int i, Slot, Count;

	for (i = 0; i < class'CoopRole'.default.ConnectedSlots.Length; i++)
	{
		Slot = class'CoopRole'.default.ConnectedSlots[i];
		if (Slot >= class'CoopRoster'.default.LoadingFlags.Length || class'CoopRoster'.default.LoadingFlags[Slot] == 0)
		{
			Count++;
		}
	}
	return Count;
}

// One stage per call: a popup closed, the Geoscape opened, or the scan started. True once the clock is far enough.
function bool PollGeoTime()
{
	local XGGeoscape Geoscape;
	local UIScreen Top;
	local int Hours;

	Geoscape = `GAME.GetGeoscape();
	Hours = class'X2StrategyGameRulesetDataStructures'.static.DifferenceInHours(Geoscape.m_kDateTime, GeoStart);
	if (Hours >= WaitArg)
	{
		return true;
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Top == none || !Top.bIsInited)
	{
		return false;
	}
	if (UIStrategyMap(Top) != none)
	{
		if (!Geoscape.IsScanning())
		{
			Geoscape.FastForward();
		}
	}
	else if (UIAvengerHUD(Top) != none || UIFacilityGrid(Top) != none || UIEventNotices(Top) != none)
	{
		`HQPRES.UIEnterStrategyMap();
	}
	else if (UIAlert(Top) != none)
	{
		`log("geotime alert=" $ UIAlert(Top).eAlertName @ "hours=" $ Hours,, 'CoopSoak');
		// its "not now" button where it has one
		if (UIAlert(Top).CanBackOut())
		{
			UIAlert(Top).OnCancelClicked(none);
		}
		else
		{
			UIAlert(Top).OnConfirmClicked(none);
		}
	}
	else
	{
		`log("geotime closed=" $ Top.Class.Name @ "hours=" $ Hours,, 'CoopSoak');
		Top.CloseScreen();
	}
	return false;
}

// One stage per call: the top alert clicked (its "not now" button where it has one), a debug red screen closed, or
// a soldier class movie (the new-soldier alert's callback plays one) ended once it has run for 3 s. True once the
// wait is met (see Run).
function bool PollAlerts()
{
	local UIScreen Top;
	local UIAlert Alert;
	local XComGameState_HeadquartersXCom XComHQ;

	Top = `SCREENSTACK.GetCurrentScreen();
	if (Top != none && !Top.bIsInited && WaitLeft > 0)
	{
		return false;
	}
	Alert = UIAlert(Top);
	if (Alert != none)
	{
		AlertsClicked++;
		`log("alerts click" @ Alert.eAlertName @ "unit=" $ class'X2StrategyGameRulesetDataStructures'.static.GetDynamicIntProperty(Alert.DisplayPropertySet, 'UnitRef'),, 'CoopSoak');
		if (Alert.CanBackOut())
		{
			Alert.OnCancelClicked(none);
		}
		else
		{
			Alert.OnConfirmClicked(none);
		}
		return WaitArg > 0 && AlertsClicked >= WaitArg;
	}
	if (UIRedScreen(Top) != none)
	{
		`log("alerts closed=" $ Top.Class.Name,, 'CoopSoak');
		Top.CloseScreen();
		return false;
	}
	if (UISoldierIntroCinematic(Top) != none)
	{
		CinematicSeconds += class'CoopHarness'.const.POLL_SECONDS;
		if (CinematicSeconds >= 3)
		{
			// the movie's own end (its finished remote event calls this)
			`log("alerts ended" @ Top.Class.Name,, 'CoopSoak');
			CinematicSeconds = 0;
			UISoldierIntroCinematic(Top).DismissScreen();
		}
		return false;
	}
	if (WaitArg < 0)
	{
		XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
		return AlertsClicked > 0 && XComHQ.QueuedDynamicPopups.Length == 0;
	}
	return WaitArg == 0 && WaitLeft <= 0 && AlertsClicked == 0;
}

// "popups queued=N units=<each queued popup's unit, 0 for none> movies=<soldier class movies seen>", lists comma-separated
static function LogPopups()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local X2StrategyGameRulesetDataStructures.DynamicPropertySet Popup;
	local string Units, Movies;
	local int i;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	for (i = 0; i < XComHQ.QueuedDynamicPopups.Length; i++)
	{
		Popup = XComHQ.QueuedDynamicPopups[i];
		Units $= (i > 0 ? "," : "") $ class'X2StrategyGameRulesetDataStructures'.static.GetDynamicIntProperty(Popup, 'UnitRef');
	}
	for (i = 0; i < XComHQ.SeenClassMovies.Length; i++)
	{
		Movies $= (i > 0 ? "," : "") $ XComHQ.SeenClassMovies[i];
	}
	`log("popups queued=" $ XComHQ.QueuedDynamicPopups.Length @ "units=" $ Units @ "movies=" $ Movies,, 'CoopSoak');
}

function EnsureMission()
{
	local int Before;

	Before = class'CoopExperiments'.static.CountLaunchableMissions();
	if (Before == 0)
	{
		class'CoopExperiments'.static.EnsureSpawned(self).SpawnMissionOf('MissionSource_GuerillaOp', 'Reward_Supplies');
	}
	`log("soakmission launchable before=" $ Before @ "after=" $ class'CoopExperiments'.static.CountLaunchableMissions(),, 'CoopSoak');
}
