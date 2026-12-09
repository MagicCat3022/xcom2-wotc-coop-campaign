//---------------------------------------------------------------------------------------
//  FILE:    CoopGeoActionSteps.uc
//  PURPOSE: Harness commands for Geoscape actions as a player makes them (tests/test_strategy.py test_geoactions,
//           test_georegions): a point of interest far from the Avenger (@spawnpoi), a click on its pin (@clicksite),
//           on its mesh on the globe (@click3d) or on its icon in the mission bar (@clickicon), the controller's A
//           button on it (@padpress), the Scan button of the site where the Avenger is (@scanbutton) and the scan key
//           (@scankey), each step logging this machine's clock for a few seconds; two regions next to the starting
//           region, one to contact and one with contact for a radio relay (@regionsetup), their Make Contact and
//           Build Relay buttons (@contact, @outpost), a click on a region's label (@regionclick), the alert of a new
//           point of interest (@poialert), the Launch button of the mission screen on top (@launchbutton), the
//           holder's flight back to Resistance HQ (@flyhome) and the length of the scan at the Avenger's site
//           (@scanlength); waits for the Avenger in flight (@waitflying), for its
//           arrival (@waitarrive, @waitarriveregion, @waitarrivehome), for a scan on the holder's clock
//           (@waitholderscan), for the holder's scan with nothing over the Geoscape (@waitscanning), for the Geoscape
//           on top (@waitmaptop), for the dialog that asks whether to leave a site's scan (@dialogyes) and for an
//           alert to confirm (@alertyes); and the Geoscape's state (@geostate).
//           A point of interest is named by its scan length in days, which @spawnpoi sets: each comes from a deck,
//           so its object ID does not follow the order of the spawns. A region is named by its index among the
//           starting region's links (RegionAt).
//           The waits hold the harness's step list (CoopHarness.WaitKind) and click Geoscape alerts away
//           (CoopLaunchSteps.ClearTop). Result lines use the 'CoopGeoAction' tag.
//---------------------------------------------------------------------------------------
class CoopGeoActionSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 180;
// a click on the Scan button or the scan key: how long its step clicks the time-sensitive mission alert away
const SCAN_CLICK_SECONDS = 5;
// a scan click's step: how often it reads the clock. An alert can stop the scan half a second after it starts (run
// 20261206-102533-test_georegions_geoactions-6k9_yz9y: a new guerrilla op), between two of the wait's looks.
const SCAN_SAMPLE_SECONDS = 0.1;

var CoopHarness Harness;
var name Mode;      // the wait under way: 'Flying', 'Arrive', 'HolderScan', 'Scanning', 'MapTop', 'Dialog', 'Alert' or 'ScanClick'
var int WaitSite;   // 'Arrive': the object ID of the point of interest, region or haven
var name WaitAlert; // 'Alert': the alert's name (UIAlert.eAlertName)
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
	else if (Parts[0] ~= "scanlength" && Parts.Length > 1)
	{
		// "@scanlength DAYS": the scan of the site where the Avenger is takes DAYS days, so its end (an alert that pauses
		// the Geoscape) does not come within a test's few seconds of scanning
		SetScanLength(int(Parts[1]));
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
		Steps.WaitSite = FindPOI(int(Parts[1])) != none ? FindPOI(int(Parts[1])).ObjectID : 0;
		Steps.StartWait('Arrive', Parts.Length > 2 ? int(Parts[2]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitarriveregion" && Parts.Length > 1)
	{
		// "@waitarriveregion INDEX [SECONDS]": as @waitarrive, at that region
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.WaitSite = RegionAt(int(Parts[1])) != none ? RegionAt(int(Parts[1])).ObjectID : 0;
		Steps.StartWait('Arrive', Parts.Length > 2 ? int(Parts[2]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitarrivehome")
	{
		// "@waitarrivehome [SECONDS]": as @waitarrive, at Resistance HQ
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.WaitSite = `XCOMHQ.StartingHaven.ObjectID;
		Steps.StartWait('Arrive', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "flyhome")
	{
		// the holder: the Avenger flies to Resistance HQ, as the "return to Resistance HQ" buttons of the alerts
		// send it
		`log("flyhome" @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
		`XCOMHQ.ReturnToResistanceHQ();
	}
	else if (Parts[0] ~= "regionsetup")
	{
		// the host, with the baton: the Resistance Communications and Resistance Radio research, room for three
		// more contacts and a free next contact; region 0 ready for contact, region 1 in contact (no popup)
		RegionSetup();
	}
	else if ((Parts[0] ~= "contact" || Parts[0] ~= "outpost") && Parts.Length > 1)
	{
		// "@contact INDEX", "@outpost INDEX": a click on that region's Make Contact or Build Relay button
		ClickRegionButton(int(Parts[1]), Parts[0] ~= "contact");
	}
	else if (Parts[0] ~= "regionclick" && Parts.Length > 1)
	{
		// "@regionclick INDEX": a click on that region's label on the map (UIStrategyMapItem_Region.BGPanel)
		RegionClick(int(Parts[1]));
	}
	else if (Parts[0] ~= "padpress" && Parts.Length > 1)
	{
		// "@padpress DAYS": that point of interest under the controller's cursor, then the A button
		PadPress(int(Parts[1]));
	}
	else if (Parts[0] ~= "alertyes" && Parts.Length > 1)
	{
		// "@alertyes NAME [SECONDS]": the alert NAME (eAlert_Contact...) on top, its confirm button clicked
		Steps = EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Steps.WaitAlert = name(Parts[1]);
		Steps.StartWait('Alert', Parts.Length > 2 ? int(Parts[2]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "poialert" && Parts.Length > 1)
	{
		// "@poialert DAYS": the alert the game raises when that point of interest appears (eAlert_NewScanningSite),
		// queued as a popup that shows only while the Geoscape is idle (bDisplayOnGeoscapeIdle) and shown on this
		// machine
		POIAlert(int(Parts[1]));
	}
	else if (Parts[0] ~= "launchbutton")
	{
		// a click on the Launch button of the mission screen on top, as a player clicks it
		LaunchButton();
	}
	else if (Parts[0] ~= "waitholderscan")
	{
		// "@waitholderscan [SECONDS]": this machine watches, and the clock it receives scans
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('HolderScan', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitscanning")
	{
		// "@waitscanning [SECONDS]": this holder's Geoscape scans on top, with no alert, dialog or prompt over it
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('Scanning', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
	}
	else if (Parts[0] ~= "waitmaptop")
	{
		// "@waitmaptop [SECONDS]": the Geoscape is the top screen, out of flight mode: its map items take a click
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait('MapTop', Parts.Length > 1 ? int(Parts[1]) : DEFAULT_WAIT_SECONDS);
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

static function SetScanLength(int Days)
{
	local XComGameState NewGameState;
	local XComGameState_ScanningSite Site;

	Site = XComGameState_ScanningSite(`XCOMHISTORY.GetGameStateForObjectID(`XCOMHQ.CurrentLocation.ObjectID));
	if (Site == none)
	{
		`log("scanlength: the Avenger is not at a site that scans",, 'CoopGeoAction');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopGeoAction: set the scan length");
	Site = XComGameState_ScanningSite(NewGameState.ModifyStateObject(Site.Class, Site.ObjectID));
	Site.SetScanHoursRemaining(Days, Days);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("scanlength site=" $ Site.ObjectID @ "days=" $ Days @ "hours=" $ Site.TotalScanHours,, 'CoopGeoAction');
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

// The region at INDEX among the starting region's links: the same region on every copy.
static function XComGameState_WorldRegion RegionAt(int Index)
{
	local XComGameState_WorldRegion Start;

	Start = XComGameState_WorldRegion(`XCOMHISTORY.GetGameStateForObjectID(`XCOMHQ.StartingRegion.ObjectID));
	if (Start == none || Index < 0 || Index >= Start.LinkedRegions.Length)
	{
		return none;
	}
	return XComGameState_WorldRegion(`XCOMHISTORY.GetGameStateForObjectID(Start.LinkedRegions[Index].ObjectID));
}

// As the HQ cheats GiveTech and SetRegionResLevel do, without their popups.
static function RegionSetup()
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech;
	local XComGameState_WorldRegion ToContact, InContact;

	History = `XCOMHISTORY;
	ToContact = RegionAt(0);
	InContact = RegionAt(1);
	if (ToContact == none || InContact == none)
	{
		`log("regionsetup: the starting region has fewer than two links",, 'CoopGeoAction');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopGeoAction: regions for contact and a relay");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', `XCOMHQ.ObjectID));
	foreach History.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		if ((Tech.GetMyTemplateName() == 'ResistanceCommunications' || Tech.GetMyTemplateName() == 'ResistanceRadio')
			&& !XComHQ.IsTechResearched(Tech.GetMyTemplateName()))
		{
			Tech = XComGameState_Tech(NewGameState.ModifyStateObject(class'XComGameState_Tech', Tech.ObjectID));
			Tech.TimesResearched++;
			Tech.bSeenResearchCompleteScreen = true;
			XComHQ.TechsResearched.AddItem(Tech.GetReference());
		}
	}
	XComHQ.BonusCommCapacity += 3;
	XComHQ.bFreeContact = true;
	if (ToContact.ResistanceLevel != eResLevel_Unlocked)
	{
		ToContact = XComGameState_WorldRegion(NewGameState.ModifyStateObject(class'XComGameState_WorldRegion', ToContact.ObjectID));
		ToContact.SetResistanceLevel(NewGameState, eResLevel_Unlocked);
	}
	if (InContact.ResistanceLevel != eResLevel_Contact)
	{
		InContact = XComGameState_WorldRegion(NewGameState.ModifyStateObject(class'XComGameState_WorldRegion', InContact.ObjectID));
		InContact.SetResistanceLevel(NewGameState, eResLevel_Contact);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("regionsetup contact=" $ ToContact.ObjectID $ ":" $ ToContact.GetMyTemplateName() @ "relay=" $ InContact.ObjectID $ ":"
		$ InContact.GetMyTemplateName() @ "start=" $ `XCOMHQ.StartingRegion.ObjectID @ "contactsLeft=" $ `XCOMHQ.GetRemainingContactCapacity(),, 'CoopGeoAction');
}

static function ClickRegionButton(int Index, bool bContact)
{
	local XComGameState_WorldRegion Region;
	local UIStrategyMapItem_Region Item;
	local UIButton Button;
	local string Step;
	local bool bClicked;

	Step = bContact ? "contact" : "outpost";
	Region = RegionAt(Index);
	if (Region == none || !TopIsMap(Step))
	{
		`log(Step $ ": no click (region=" $ (Region != none ? Region.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	Item = UIStrategyMapItem_Region(`HQPRES.StrategyMap2D.GetMapItem(Region));
	if (Item == none)
	{
		`log(Step $ ": no pin for region=" $ Region.ObjectID,, 'CoopGeoAction');
		return;
	}
	// the pin shows its buttons as the region's state stands (the map refreshes them on its next update)
	Item.UpdateFlyoverText();
	Button = bContact ? Item.ContactButton : Item.OutpostButton;
	`log(Step @ "region=" $ Region.ObjectID @ "level=" $ int(Region.ResistanceLevel) @ "visible=" $ class'CoopHarness'.static.BoolStr(Button.bIsVisible)
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	bClicked = Button.Click();
	`log(Step @ "done clicked=" $ class'CoopHarness'.static.BoolStr(bClicked)
		@ "top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen()) @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function RegionClick(int Index)
{
	local XComGameState_WorldRegion Region;
	local UIStrategyMapItem_Region Item;
	local array<string> Args;

	Region = RegionAt(Index);
	if (Region == none || !TopIsMap("regionclick"))
	{
		`log("regionclick: no click (region=" $ (Region != none ? Region.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	Item = UIStrategyMapItem_Region(`HQPRES.StrategyMap2D.GetMapItem(Region));
	if (Item == none || Item.BGPanel == none)
	{
		`log("regionclick: no label for region=" $ Region.ObjectID,, 'CoopGeoAction');
		return;
	}
	`log("regionclick region=" $ Region.ObjectID @ "item=" $ Item.Class.Name @ "scannable=" $ class'CoopHarness'.static.BoolStr(Region.CanBeScanned())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	Item.BGPanel.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, Args);
	`log("regionclick done top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function PadPress(int Days)
{
	local XComGameState_PointOfInterest POI;
	local UIStrategyMap Map;
	local UIStrategyMapItem Item;

	POI = FindPOI(Days);
	if (POI == none || !TopIsMap("padpress"))
	{
		`log("padpress: no press (poi=" $ (POI != none ? POI.ObjectID : 0) $ ")",, 'CoopGeoAction');
		return;
	}
	Map = `HQPRES.StrategyMap2D;
	Item = Map.GetMapItem(POI);
	`log("padpress poi=" $ POI.ObjectID @ "map=" $ Map.Class.Name @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	// the map item nearest the controller's cursor is the selected one (UIStrategyMap.SelectMapItemNearestLocation)
	Map.SetSelectedMapItem(Item);
	Map.OnUnrealCommand(class'UIUtilities_Input'.const.FXS_BUTTON_A, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
	`log("padpress done top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function LaunchButton()
{
	local UIMission Screen;
	local UIButton Button;
	local bool bClicked;

	// the mission screen's first look opens alerts over it (the sitrep intro)
	class'CoopLaunchSteps'.static.ClearTop();
	Screen = UIMission(`SCREENSTACK.GetCurrentScreen());
	if (Screen == none)
	{
		`log("launchbutton: no mission screen on top (top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen()) $ ")",, 'CoopGeoAction');
		return;
	}
	// with a mouse the Launch button is ConfirmButton; with a controller most mission screens show Button1
	Button = (Screen.ConfirmButton != none && Screen.ConfirmButton.bIsVisible) ? Screen.ConfirmButton : Screen.Button1;
	if (Button == none)
	{
		`log("launchbutton: no Launch button on" @ Screen.Class.Name,, 'CoopGeoAction');
		return;
	}
	`log("launchbutton" @ Screen.Class.Name @ "button=" $ Button.MCName @ "disabled=" $ class'CoopHarness'.static.BoolStr(Button.IsDisabled)
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
	bClicked = Button.Click();
	`log("launchbutton done clicked=" $ class'CoopHarness'.static.BoolStr(bClicked)
		@ "top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen()) @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
}

static function POIAlert(int Days)
{
	local XComGameState_PointOfInterest POI;
	local XComHQPresentationLayer HQPres;
	local DynamicPropertySet PropertySet;

	POI = FindPOI(Days);
	if (POI == none)
	{
		`log("poialert: no point of interest of" @ Days @ "days",, 'CoopGeoAction');
		return;
	}
	// XComHQPresentationLayer.UIPointOfInterestAlert, not shown at once: it shows when the Geoscape screen is on top
	// (XComPresentationLayerBase.IsPropertySetApplicableForDisplay)
	HQPres = `HQPRES;
	class'XComPresentationLayerBase'.static.BuildUIAlert(PropertySet, 'eAlert_NewScanningSite', HQPres.POIAlertCB, '',
		"Geoscape_POIReveal", false);
	class'X2StrategyGameRulesetDataStructures'.static.AddDynamicIntProperty(PropertySet, 'POIRef', POI.ObjectID);
	class'XComPresentationLayerBase'.static.QueueDynamicPopup(PropertySet);
	HQPres.DisplayQueuedDynamicPopups();
	`log("poialert poi=" $ POI.ObjectID @ "top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
		@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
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
	`log("wait" $ Locs(Kind) @ (Kind == 'Arrive' ? "site=" $ WaitSite : (Kind == 'Alert' ? string(WaitAlert) : "")) @ "seconds=" $ Seconds,, 'CoopGeoAction');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
	if (Kind == 'ScanClick')
	{
		SetTimer(SCAN_SAMPLE_SECONDS, true, nameof(LogState));
	}
	else
	{
		ClearTimer(nameof(LogState));
	}
}

// The wait's state line, logged when it changes: the screen on top, the Avenger's flight, the baton and the time
// scale (FlightState).
function LogState()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local UIStrategyMap Map;
	local string Seen;

	XComHQ = `XCOMHQ;
	Map = `HQPRES.StrategyMap2D;
	Seen = "top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen()) @ class'CoopLaunchSteps'.static.FlightState()
		@ "location=" $ XComHQ.CurrentLocation.ObjectID
		@ "flightmode=" $ class'CoopHarness'.static.BoolStr(Map != none && Map.m_eUIState == eSMS_Flight)
		@ "hostscale=" $ int(class'CoopGeoWatch'.default.HostScale);
	if (Seen != LastState)
	{
		LastState = Seen;
		`log("wait" $ Locs(Mode) @ Seen,, 'CoopGeoAction');
	}
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local UIAlert Alert;
	local UIStrategyMap Map;
	local UIScreen Top;
	local TDialogueBoxData Dialog;
	local XGGeoscape Geo;
	local bool bMet, bDone;

	XComHQ = `XCOMHQ;
	Map = `HQPRES.StrategyMap2D;
	Geo = `GAME.GetGeoscape();
	if (Mode != 'Dialog' && Mode != 'Alert')
	{
		// a time-sensitive mission's alert: its "not now" scans anyway (TimeSensitiveMissionCB)
		class'CoopLaunchSteps'.static.ClearTop();
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	LogState();
	switch (Mode)
	{
	case 'Flying':
		bMet = XComHQ.IsCurrentlyInFlight();
		break;
	case 'Arrive':
		bMet = WaitSite != 0 && XComHQ.CurrentLocation.ObjectID == WaitSite && !XComHQ.IsCurrentlyInFlight()
			&& (Map == none || Map.m_eUIState != eSMS_Flight);
		break;
	case 'MapTop':
		bMet = Map != none && Top == Map && Map.m_eUIState != eSMS_Flight;
		break;
	case 'HolderScan':
		bMet = !class'CoopSession'.default.bHasBaton && class'CoopGeoWatch'.default.HostScale >= class'XGGeoscape'.const.TWELVE_HOURS;
		break;
	case 'Scanning':
		bMet = Map != none && Top == Map && Map.m_eUIState != eSMS_Flight && Geo.IsScanning() && !class'CoopBatonPrompt'.default.bOpen;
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
	case 'Alert':
		Alert = UIAlert(Top);
		if (Alert != none && Alert.eAlertName == WaitAlert && Alert.Button1 != none)
		{
			`log("alertyes" @ WaitAlert @ "disabled=" $ class'CoopHarness'.static.BoolStr(Alert.Button1.IsDisabled) @ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
			bMet = Alert.Button1.Click();
			`log("alertyes done clicked=" $ class'CoopHarness'.static.BoolStr(bMet) @ "top=" $ class'CoopLaunchSteps'.static.ScreenName(`SCREENSTACK.GetCurrentScreen())
				@ class'CoopLaunchSteps'.static.FlightState(),, 'CoopGeoAction');
		}
		break;
	case 'ScanClick':
		// a click, not a check: the step ends once its seconds are up
		bDone = WaitLeft <= 0;
		if (bDone)
		{
			`log("scanclick done scanning=" $ class'CoopHarness'.static.BoolStr(Geo != none && Geo.IsScanning()),, 'CoopGeoAction');
		}
		bMet = bDone;
		break;
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		ClearTimer(nameof(LogState));
		`log("wait" @ Mode @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// What the history holds of the Avenger's flight, compared across the copies; then each point of interest's scan,
// for the log (its percentage follows the local clock); then each region with contact or a scan for one (object
// ID, resistance level, c: contact scan, o: relay scan), compared across the copies.
static function LogGeoState()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_PointOfInterest POI;
	local XComGameState_WorldRegion Region;
	local string Scans, Regions;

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
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_WorldRegion', Region)
	{
		if (Region.ResistanceLevel >= eResLevel_Contact || Region.bCanScanForContact || Region.bCanScanForOutpost)
		{
			Regions @= Region.ObjectID $ ":" $ int(Region.ResistanceLevel) $ (Region.bCanScanForContact ? "c" : "")
				$ (Region.bCanScanForOutpost ? "o" : "");
		}
	}
	`log("georegions" $ Regions,, 'CoopGeoAction');
}
