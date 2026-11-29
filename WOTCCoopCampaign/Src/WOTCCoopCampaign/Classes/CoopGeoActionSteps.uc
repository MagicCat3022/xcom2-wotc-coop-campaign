//---------------------------------------------------------------------------------------
//  FILE:    CoopGeoActionSteps.uc
//  PURPOSE: Harness commands for Geoscape actions as a player makes them (tests/test_strategy.py test_geoactions):
//           a point of interest far from the Avenger (@spawnpoi), a click on its pin (@clicksite), on its mesh on the
//           globe (@click3d) or on its icon in the mission bar (@clickicon), the Scan button of the site where the
//           Avenger is (@scanbutton) and the scan key (@scankey), each step logging this machine's clock for a few
//           seconds; waits for the Avenger in flight (@waitflying), for its arrival (@waitarrive), for a scan on the
//           holder's clock (@waitholderscan), and for the dialog that asks whether to leave a site's scan
//           (@dialogyes); and the Geoscape's state (@geostate).
//           A point of interest is named by its scan length in days, which @spawnpoi sets: each comes from a deck,
//           so its object ID does not follow the order of the spawns.
//           The waits hold the harness's step list (CoopHarness.WaitKind) and click Geoscape alerts away
//           (CoopLaunchSteps.ClearTop). Result lines use the 'CoopGeoAction' tag.
//---------------------------------------------------------------------------------------
class CoopGeoActionSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 180;
// a click on the Scan button or the scan key: how long its step clicks the time-sensitive mission alert away
const SCAN_CLICK_SECONDS = 5;

var CoopHarness Harness;
var name Mode;      // the wait under way: 'Flying', 'Arrive', 'HolderScan', 'Dialog' or 'ScanClick'
var int WaitDays;   // 'Arrive': the point of interest
var float WaitLeft;
var string LastState;

static function CoopGeoActionSteps EnsureSpawned(Actor Spawner)
{
	local CoopGeoActionSteps Steps;

	foreach Spawner.AllActors(class'CoopGeoActionSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopGeoActionSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;
	local CoopGeoActionSteps Steps;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "spawnpoi" && Parts.Length > 1)
	{
		// "@spawnpoi DAYS": a point of interest on the continent farthest from the Avenger, with a scan of DAYS days,
		// as the HQ cheat SpawnPOI makes one (no popup)
		SpawnPOI(int(Parts[1]));
	}
	else if (Parts[0] ~= "clicksite" && Parts.Length > 1)
	{
		// "@clicksite DAYS": a click on the pin of that point of interest (its UIScanButton), as a player clicks it
		ClickSite(int(Parts[1]));
	}
	else if (Parts[0] ~= "clickicon" && Parts.Length > 1)
	{
		// "@clickicon DAYS": a click on that point of interest's icon in the mission bar at the bottom of the map
		ClickIcon(int(Parts[1]));
	}
	else if (Parts[0] ~= "click3d" && Parts.Length > 1)
	{
		// "@click3d DAYS": a click on that point of interest's mesh on the globe (UIStrategyMapItem3D)
		Click3D(int(Parts[1]));
	}
	else if (Parts[0] ~= "scanbutton")
	{
		// the Scan button on the pin of the site where the Avenger is, as a player clicks it; the step then clicks
		// away the alert of a time-sensitive mission ("scan anyway") for a few seconds
		if (TopIsMap("scanbutton"))
		{
			ScanButton();
		}
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.StartWait('ScanClick', SCAN_CLICK_SECONDS);
	}
	else if (Parts[0] ~= "scankey")
	{
		// the scan key (Space) on the Geoscape, then as @scanbutton
		if (TopIsMap("scankey"))
		{
			`log("scankey" @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
			`HQPRES.StrategyMap2D.OnUnrealCommand(class'UIUtilities_Input'.const.FXS_KEY_SPACEBAR, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		}
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.StartWait('ScanClick', SCAN_CLICK_SECONDS);
	}
	else if (Parts[0] ~= "dialogyes")
	{
		// "@dialogyes [SECONDS]": the dialog that asks whether to leave the scan of the site where the Avenger is
		// (XComGameState_GeoscapeEntity.DisplayInterruptionPopup), accepted; met without one once the Avenger flies
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('Dialog', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitflying")
	{
		// "@waitflying [SECONDS]": the history has the Avenger in flight
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('Flying', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitarrive" && Parts.Length > 1)
	{
		// "@waitarrive DAYS [SECONDS]": the Avenger has landed at that point of interest and this machine's map has
		// left its flight mode
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.WaitDays = int(Parts[1]);
		Steps.StartWait('Arrive', Parts.Length > 2 ? int(Parts[2]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitholderscan")
	{
		// "@waitholderscan [SECONDS]": this machine watches, and the clock it receives scans
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('HolderScan', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "geostate")
	{
		LogGeoState();
	}
	else
	{
		return false;
	}
	return true;
}

// The available point of interest whose scan takes DAYS days (@spawnpoi).
static function XComGameState_PointOfInterest FindPOI(int Days)
{
	local XComGameState_PointOfInterest POI;
	local float Rate;

	Rate = `XCOMHQ.CurrentScanRate;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_PointOfInterest', POI)
	{
		if (POI.bAvailable && Round(float(POI.TotalScanHours) / (24.0f * Rate)) == Days)
		{
			return POI;
		}
	}
	return none;
}

static function SpawnPOI(int Days)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Continent Continent, Far;
	local Vector2D From, To;
	local float Distance, FarDistance;
	local XComGameState_PointOfInterest POI;
	local StateObjectReference POIRef;

	History = `XCOMHISTORY;
	XComHQ = `XCOMHQ;
	// the continent farthest from the Avenger (the map wraps east to west): the longest flight
	From = XComHQ.Get2DLocation();
	foreach History.IterateByClassType(class'XComGameState_Continent', Continent)
	{
		To = Continent.Get2DLocation();
		To.X = Abs(To.X - From.X);
		To.X = FMin(To.X, 1.0f - To.X);
		To.Y -= From.Y;
		Distance = Sqrt(To.X * To.X + To.Y * To.Y);
		if (Far == none || Distance > FarDistance)
		{
			Far = Continent;
			FarDistance = Distance;
		}
	}
	if (Far == none || FindPOI(Days) != none)
	{
		`log("spawnpoi: no point of interest of" @ Days @ "days",, 'CoopGeoAction');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopGeoAction: spawn a point of interest");
	POIRef = class'UIUtilities_Strategy'.static.GetResistanceHQ().ChoosePOI(NewGameState);
	POI = XComGameState_PointOfInterest(NewGameState.GetGameStateForObjectID(POIRef.ObjectID));
	POI.Spawn(NewGameState);
	POI.bTriggerAppearedPopup = false;
	POI.bNeedsAppearedPopup = false;
	POI.SetScanHoursRemaining(Days, Days);
	POI.Continent = Far.GetReference();
	POI.SetLocation(Far);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("spawnpoi id=" $ POI.ObjectID @ "days=" $ Days @ "continent=" $ Far.GetMyTemplateName()
		@ "distance=" $ FarDistance,, 'CoopGeoAction');
}

// True when the Geoscape is the top screen and not in flight mode: the map items take a click only then.
static function bool TopIsMap(string Step)
{
	local UIStrategyMap Map;
	local UIScreen Top;

	class'CoopLaunchSteps'.static.ClearTop();
	Map = `HQPRES.StrategyMap2D;
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Map == none || Top != Map || Map.m_eUIState == eSMS_Flight)
	{
		`log(Step $ ": the Geoscape takes no click (top=" $ class'CoopLaunchSteps'.static.ScreenName(Top)
			@ "flightmode=" $ class'CoopHarness'.static.BoolStr(Map != none && Map.m_eUIState == eSMS_Flight) $ ")",, 'CoopGeoAction');
		return false;
	}
	return true;
}

static function ClickSite(int Days)
{
	local XComGameState_PointOfInterest POI;
	local UIStrategyMapItem_POI Item;
	local array<string> Args;

	POI = FindPOI(Days);
	if (POI == none || !TopIsMap("clicksite"))
	{
		`log("clicksite: no click (poi=" $ (POI != none ? POI.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	Item = UIStrategyMapItem_POI(`HQPRES.StrategyMap2D.GetMapItem(POI));
	if (Item == none || Item.ScanButton == none)
	{
		`log("clicksite: no pin for poi=" $ POI.ObjectID,, 'CoopGeoAction');
		return;
	}
	`log("clicksite poi=" $ POI.ObjectID @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	Args.AddItem("bgButton");
	Item.ScanButton.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, Args);
	`log("clicksite done top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function ClickIcon(int Days)
{
	local XComGameState_PointOfInterest POI;
	local UIStrategyMap_MissionIcon Icon, Pick;
	local array<string> Args;
	local string Seen;

	POI = FindPOI(Days);
	if (POI == none || !TopIsMap("clickicon"))
	{
		`log("clickicon: no click (poi=" $ (POI != none ? POI.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	foreach `HQPRES.StrategyMap2D.MissionItemUI.MissionIcons(Icon)
	{
		if (Icon.ScanSite != none)
		{
			Seen @= string(Icon.ScanSite.ObjectID);
			if (Icon.ScanSite.ObjectID == POI.ObjectID)
			{
				Pick = Icon;
			}
		}
	}
	if (Pick == none)
	{
		`log("clickicon: no icon for poi=" $ POI.ObjectID @ "(sites:" $ Seen $ ")",, 'CoopGeoAction');
		return;
	}
	`log("clickicon poi=" $ POI.ObjectID @ "class=" $ Pick.Class.Name @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	// UIIcon runs its click on the delayed mouse up
	Pick.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP_DELAYED, Args);
	`log("clickicon done top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function Click3D(int Days)
{
	local XComGameState_PointOfInterest POI;
	local UIStrategyMapItem Item;

	POI = FindPOI(Days);
	if (POI == none || !TopIsMap("click3d"))
	{
		`log("click3d: no click (poi=" $ (POI != none ? POI.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	Item = `HQPRES.StrategyMap2D.GetMapItem(POI);
	if (Item == none || Item.MapItem3D == none)
	{
		`log("click3d: no mesh for poi=" $ POI.ObjectID,, 'CoopGeoAction');
		return;
	}
	`log("click3d poi=" $ POI.ObjectID @ "class=" $ Item.MapItem3D.Class.Name @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	Item.MapItem3D.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, 0);
	`log("click3d done top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function ScanButton()
{
	local XComGameState_ScanningSite Site;
	local UIStrategyMapItem Item;
	local UIScanButton Button;
	local array<string> Args;

	Site = `XCOMHQ.GetCurrentScanningSite();
	Item = Site != none ? `HQPRES.StrategyMap2D.GetMapItem(Site) : none;
	if (UIStrategyMapItem_POI(Item) != none)
	{
		Button = UIStrategyMapItem_POI(Item).ScanButton;
	}
	if (Button == none)
	{
		`log("scanbutton: no Scan button where the Avenger is (site=" $ (Site != none ? Site.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	`log("scanbutton site=" $ Site.ObjectID @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	Args.AddItem("scanScannerButton");
	Button.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, Args);
}

function StartWait(name Kind, int Seconds)
{
	WaitLeft = float(Seconds);
	LastState = "";
	Mode = Kind;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ (Kind == 'Arrive' ? "days=" $ WaitDays : "") @ "seconds=" $ Seconds,, 'CoopGeoAction');
	SetTimer(1.0f, true, nameof(PollWait));
}

function PollWait()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_PointOfInterest POI;
	local UIStrategyMap Map;
	local UIScreen Top;
	local TDialogueBoxData Dialog;
	local XGGeoscape Geo;
	local string Seen;
	local bool bMet, bDone;

	XComHQ = `XCOMHQ;
	Map = `HQPRES.StrategyMap2D;
	Geo = `GAME.GetGeoscape();
	if (Mode != 'Dialog')
	{
		// a time-sensitive mission's alert: its "not now" scans anyway (TimeSensitiveMissionCB)
		class'CoopLaunchSteps'.static.ClearTop();
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	Seen = "top=" $ class'CoopLaunchSteps'.static.ScreenName(Top) @ class'CoopLaunchSteps'.static.FlightState()
		@ "location=" $ XComHQ.CurrentLocation.ObjectID
		@ "flightmode=" $ class'CoopHarness'.static.BoolStr(Map != none && Map.m_eUIState == eSMS_Flight)
		@ "hostscale=" $ int(class'CoopGeoWatch'.default.HostScale);
	if (Seen != LastState)
	{
		LastState = Seen;
		`log("wait" $ Locs(Mode) @ Seen,, 'CoopGeoAction');
	}
	switch (Mode)
	{
	case 'Flying':
		bMet = XComHQ.IsCurrentlyInFlight();
		break;
	case 'Arrive':
		POI = FindPOI(WaitDays);
		bMet = POI != none && XComHQ.CurrentLocation.ObjectID == POI.ObjectID && !XComHQ.IsCurrentlyInFlight()
			&& (Map == none || Map.m_eUIState != eSMS_Flight);
		break;
	case 'HolderScan':
		bMet = !class'CoopSession'.default.bHasBaton && class'CoopGeoWatch'.default.HostScale >= class'XGGeoscape'.const.TWELVE_HOURS;
		break;
	case 'Dialog':
		if (UIDialogueBox(Top) != none && !class'CoopBatonPrompt'.default.bOpen && UIDialogueBox(Top).GetTopDialogBoxData(Dialog))
		{
			`log("dialogyes title=" $ Dialog.strTitle @ "text=" $ Dialog.strText,, 'CoopGeoAction');
			UIDialogueBox(Top).OnAccept();
			bMet = true;
		}
		else if (XComHQ.IsCurrentlyInFlight())
		{
			`log("dialogyes: none, the Avenger flies",, 'CoopGeoAction');
			bMet = true;
		}
		break;
	case 'ScanClick':
		// a click, not a check: the step ends once its seconds are up
		bDone = WaitLeft <= 1.0f;
		if (bDone)
		{
			`log("scanclick done scanning=" $ class'CoopHarness'.static.BoolStr(Geo != none && Geo.IsScanning()),, 'CoopGeoAction');
		}
		bMet = bDone;
		break;
	}
	WaitLeft -= 1.0f;
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		`log("wait" @ Mode @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// What the history holds of the Avenger's flight, compared across the copies; then each point of interest's scan,
// for the log (its percentage follows the local clock).
static function LogGeoState()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_PointOfInterest POI;
	local string Scans;

	XComHQ = `XCOMHQ;
	`log("geostate location=" $ XComHQ.CurrentLocation.ObjectID @ "destination=" $ XComHQ.SelectedDestination.ObjectID
		@ "avenger=" $ (XComHQ.IsCurrentlyInFlight() ? "flying" : "landed"),, 'CoopGeoAction');
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_PointOfInterest', POI)
	{
		if (POI.bAvailable)
		{
			Scans @= POI.ObjectID $ ":" $ POI.TotalScanHours $ "h:" $ POI.GetScanPercentComplete() $ "%";
		}
	}
	`log("geoscans" $ Scans,, 'CoopGeoAction');
}
