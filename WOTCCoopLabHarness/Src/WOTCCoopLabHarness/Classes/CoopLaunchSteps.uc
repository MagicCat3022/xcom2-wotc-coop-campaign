//---------------------------------------------------------------------------------------
//  FILE:    CoopLaunchSteps.uc
//  PURPOSE: Harness commands for a mission launched as a player launches it (tests/test_mission.py
//           test_geolaunch): a mission in a neighbouring region (@spawnfar), the mission's map item clicked on the
//           Geoscape (@openmission), the mission screen's Launch button (@missionlaunch), Squad Select's Launch
//           button (@squadlaunch) once the squad has lined up (@waitlineup), a click on the arrow of a slot's owner in
//           Squad Select, on the GIVE in its middle that asks to give its soldier, or the key that drops the preview (@squadowner),
//           and waits for a screen (@waitscreen: on the stack; @waitdrawn, @waitundrawn:
//           drawn or not), for the co-op tag's text (@waittag) or for the end of a guest's post-mission screens
//           (@waitendscreens).
//           The waits hold the harness's step list (CoopHarness.WaitKind, as CoopSoakSteps does), click Geoscape
//           alerts away as @geotime does, and log the Geoscape clock and the flights of the Avenger and the
//           Skyranger each time they change. Result lines use the 'CoopLaunch' tag.
//---------------------------------------------------------------------------------------
class CoopLaunchSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 240;
// @waitundrawn UINarrativeCommLink ends once the comm link has stayed gone this long: the Avenger plays Central's
// supply line again about 2 s after the portrait goes, before the line is queued (runs 20261209-174916-
// test_gallery[avenger]-vtbu2ql8: back 1.9 s after the wait; 20261209-181813-test_gallery[avenger]-_3b5twgt: 1.8 s)
const COMM_QUIET_SECONDS = 4.0;

var CoopHarness Harness;
var name Mode;  // the wait under way: 'Screen', 'Lineup', 'Top', 'Drawn', 'Undrawn', 'Tag' or 'EndScreens'
var string WaitText;   // @waittag
var array<name> WaitClasses;
var float WaitLeft;
var string LastState;
var float QuietSince;  // when the comm link went for the 'Undrawn' wait (RealTimeSeconds), or -1 while it shows

static function CoopLaunchSteps EnsureSpawned(Actor Spawner)
{
	local CoopLaunchSteps Steps;

	foreach Spawner.AllActors(class'CoopLaunchSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopLaunchSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	if (Left(Cmd, 9) ~= "spawnfar ")
	{
		// "@spawnfar SOURCE REWARD": a mission of SOURCE in a region next to the Avenger's, as the HQ cheat
		// SpawnMission makes one in the starting region: its launch flies the Avenger to that region first
		SpawnFar(Mid(Cmd, 9));
	}
	else if (Left(Cmd, 12) ~= "openmission ")
	{
		// "@openmission SOURCE" (on the Geoscape): the first available mission of SOURCE, clicked on the map as a
		// player clicks it (UIStrategyMapItem.OnMouseEvent); its mission screen opens
		OpenMission(name(Mid(Cmd, 12)));
	}
	else if (Cmd ~= "missionlaunch")
	{
		// the Launch button of the mission screen on top, as a click on it (every UIMission's Launch button calls
		// OnLaunchClicked)
		MissionLaunch();
	}
	else if (Left(Cmd, 10) ~= "waitlineup")
	{
		// "@waitlineup [SECONDS]": Squad Select's soldiers have walked up and its buttons are up
		// (UISquadSelect.bReceivedWalkupEvent); a player takes input from then on
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait("UISquadSelect" @ Mid(Cmd, 11), 'Lineup');
	}
	else if (Cmd ~= "squadlaunch")
	{
		// Squad Select's Launch button, as a click on it: the squad boards and the Skyranger leaves. A strip that still
		// previews a player asks first (CoopSlotOwner.PressLaunch): the dialog waits for @dialogok or @dialogcancel
		SquadLaunch();
	}
	else if (Left(Cmd, 11) ~= "squadowner ")
	{
		// "@squadowner PLACE next|prev|give|cancel": a click on the right or the left arrow of the owner strip under the
		// soldier at PLACE, counted from 1 at the left of Squad Select's screen; "give": a click on the GIVE in the
		// middle of the strip that asks to give the previewed soldier (the dialog then waits for @dialogok); "cancel": B or Escape
		SquadOwner(Mid(Cmd, 11));
	}
	else if (Left(Cmd, 11) ~= "waitscreen ")
	{
		// "@waitscreen CLASS[,CLASS] [SECONDS]": a screen of one of the classes is on the stack
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Mid(Cmd, 11), 'Screen');
	}
	else if (Left(Cmd, 8) ~= "waittop ")
	{
		// "@waittop CLASS[,CLASS] [SECONDS]": a screen of one of the classes is the top screen once the alerts over it
		// are clicked away (the Geoscape for @openmission, a mission screen for @missionlaunch)
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Mid(Cmd, 8), 'Top');
	}
	else if (Left(Cmd, 10) ~= "waitdrawn ")
	{
		// "@waitdrawn CLASS[,CLASS] [SECONDS]": a screen of one of the classes is drawn (visible, in a shown movie), as
		// a shot's "shot: drawn ... on CLASS" lines need it; waits for a screen that opens with an animation
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Mid(Cmd, 10), 'Drawn');
	}
	else if (Left(Cmd, 12) ~= "waitundrawn ")
	{
		// "@waitundrawn CLASS[,CLASS] [SECONDS]": no screen of the classes is drawn any more (a comm link's voice line
		// has ended, and no other plays or waits)
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait(Mid(Cmd, 12), 'Undrawn');
	}
	else if (Left(Cmd, 8) ~= "waittag ")
	{
		// "@waittag TEXT": the co-op tag on the HUD is drawn with TEXT in it ("Co-op (4)"): the panel takes a change of
		// the roster at its next refresh, so a shot of the count waits for it
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartTagWait(Mid(Cmd, 8));
	}
	else if (Left(Cmd, 14) ~= "waitendscreens")
	{
		// "@waitendscreens [SECONDS]" (a guest back on its Avenger): its post-mission screens are over, ended by its
		// player, @endscreen or CoopEndScreenSkip (CoopDebrief.Closed)
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartWait("CoopAfterActionView" @ Mid(Cmd, 15), 'EndScreens');
	}
	else
	{
		return false;
	}
	return true;
}

static function OpenMission(name Source)
{
	local XComGameState_MissionSite Mission, Pick;
	local XComGameState_HeadquartersXCom XComHQ;
	local UIStrategyMap Map;
	local UIScreen Top;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Source == Source && Mission.Available)
		{
			Pick = Mission;
			break;
		}
	}
	if (Pick == none)
	{
		`log("openmission: no available mission of" @ Source,, 'CoopLaunch');
		return;
	}
	XComHQ = `XCOMHQ;
	`log("openmission id=" $ Pick.ObjectID @ "source=" $ Source @ "region=" $ RegionName(Pick.Region)
		@ "avengerRegion=" $ RegionName(XComHQ.Region) @ "requiresAvenger=" $ class'CoopFormat'.static.BoolStr(Pick.RequiresAvenger())
		@ "skyrangerTravel=" $ class'CoopFormat'.static.BoolStr(Pick.GetMissionSource().bRequiresSkyrangerTravel) @ FlightState(),, 'CoopLaunch');
	ClearTop();
	// the map item ignores a click unless the Geoscape is the top screen and nothing flies
	Map = `HQPRES.StrategyMap2D;
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Map == none || Top != Map || Map.m_eUIState == eSMS_Flight)
	{
		`log("openmission: the Geoscape takes no click (top=" $ ScreenName(Top) $ ")",, 'CoopLaunch');
		return;
	}
	Pick.AttemptSelectionCheckInterruption();
	`log("openmission top=" $ ScreenName(`SCREENSTACK.GetCurrentScreen()),, 'CoopLaunch');
}

static function SpawnFar(string Args)
{
	local array<string> Parts;
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersResistance ResHQ;
	local XComGameState_WorldRegion Home, Region;
	local XComGameState_MissionSite MissionState;
	local X2StrategyElementTemplateManager StratMgr;
	local X2MissionSourceTemplate MissionSource;
	local X2RewardTemplate RewardTemplate;
	local XComGameState_Reward RewardState;
	local array<XComGameState_Reward> MissionRewards;
	local StateObjectReference LinkRef;

	Parts = SplitString(Args, " ", true);
	History = `XCOMHISTORY;
	XComHQ = `XCOMHQ;
	Home = XComGameState_WorldRegion(History.GetGameStateForObjectID(XComHQ.Region.ObjectID));
	if (Home != none)
	{
		foreach Home.LinkedRegions(LinkRef)
		{
			Region = XComGameState_WorldRegion(History.GetGameStateForObjectID(LinkRef.ObjectID));
			if (Region != none)
			{
				break;
			}
		}
	}
	StratMgr = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	if (Parts.Length >= 2)
	{
		MissionSource = X2MissionSourceTemplate(StratMgr.FindStrategyElementTemplate(name(Parts[0])));
		RewardTemplate = X2RewardTemplate(StratMgr.FindStrategyElementTemplate(name(Parts[1])));
	}
	if (Region == none || MissionSource == none || RewardTemplate == none)
	{
		`log("spawnfar: no mission for '" $ Args $ "' (avengerRegion=" $ RegionName(XComHQ.Region) $ ")",, 'CoopLaunch');
		return;
	}
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopLaunch: spawn a mission in a neighbouring region");
	RewardState = RewardTemplate.CreateInstanceFromTemplate(NewGameState);
	RewardState.GenerateReward(NewGameState, ResHQ.GetMissionResourceRewardScalar(RewardState), Region.GetReference());
	MissionRewards.AddItem(RewardState);
	MissionState = XComGameState_MissionSite(NewGameState.CreateNewStateObject(class'XComGameState_MissionSite'));
	MissionState.BuildMission(MissionSource, Region.GetRandom2DLocationInRegion(), Region.GetReference(), MissionRewards);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	`log("spawnfar id=" $ MissionState.ObjectID @ "source=" $ Parts[0] @ "region=" $ RegionName(Region.GetReference())
		@ "avengerRegion=" $ RegionName(XComHQ.Region),, 'CoopLaunch');
}

static function MissionLaunch()
{
	local UIMission Screen;

	// a debug red screen the mission screen raised (a map's missing encounter list) sits over it
	ClearTop();
	Screen = UIMission(`SCREENSTACK.GetCurrentScreen());
	if (Screen == none)
	{
		`log("missionlaunch: no mission screen on top (top=" $ ScreenName(`SCREENSTACK.GetCurrentScreen()) $ ")",, 'CoopLaunch');
		return;
	}
	`log("missionlaunch" @ Screen.Class.Name @ FlightState(),, 'CoopLaunch');
	Screen.OnLaunchClicked(none);
	`log("missionlaunch top=" $ ScreenName(`SCREENSTACK.GetCurrentScreen()) @ FlightState(),, 'CoopLaunch');
}

static function SquadLaunch()
{
	local UISquadSelect SquadSelect;
	local UIButton Button;

	SquadSelect = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	if (SquadSelect == none)
	{
		`log("squadlaunch: no Squad Select",, 'CoopLaunch');
		return;
	}
	Button = SquadSelect.LaunchButton;
	`log("squadlaunch canLaunch=" $ class'CoopFormat'.static.BoolStr(SquadSelect.CanLaunchMission())
		@ "squad=" $ `XCOMHQ.Squad.Length @ "mission=" $ `XCOMHQ.MissionRef.ObjectID @ FlightState(),, 'CoopLaunch');
	if (Button == none || Button.IsDisabled || Button.OnClickedDelegate == none)
	{
		`log("squadlaunch: the Launch button takes no click",, 'CoopLaunch');
		return;
	}
	Button.OnClickedDelegate(Button);
}

static function SquadOwner(string Args)
{
	local array<string> Parts, NoArgs;
	local array<UISquadSelect_ListItem> Items;
	local UISquadSelect SquadSelect;
	local CoopSlotOwner Strip;
	local UIPanel Arrow;
	local int Place;

	Parts = SplitString(Args, " ", true);
	SquadSelect = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	if (SquadSelect == none || Parts.Length < 2)
	{
		`log("squadowner: no Squad Select or no arguments" @ Args,, 'CoopLaunch');
		return;
	}
	Items = class'UIScreenListener_CoopSquadAssign'.static.ShownItems(SquadSelect, class'UIScreenListener_CoopSquadAssign'.static.SquadSize());
	Place = int(Parts[0]);
	Strip = (Place >= 1 && Place <= Items.Length) ? class'UIScreenListener_CoopSquadAssign'.static.FindStrip(Items[Place - 1]) : none;
	if (Strip == none || !Strip.bIsVisible)
	{
		`log("squadowner: no strip to click at place" @ Place @ "of" @ Items.Length,, 'CoopLaunch');
		return;
	}
	if (Parts[1] ~= "cancel")
	{
		`log("squadowner place" @ Place @ "squad slot" @ Strip.SquadIndex @ "cancel",, 'CoopLaunch');
		Strip.CancelPreview();
		return;
	}
	if (Parts[1] ~= "give")
	{
		Arrow = Strip.GiveHit;
	}
	else
	{
		Arrow = (Parts[1] ~= "prev") ? Strip.PrevHit : Strip.NextHit;
	}
	if (Arrow == none || !Arrow.bIsVisible)
	{
		`log("squadowner: no click area for" @ Parts[1] @ "at place" @ Place,, 'CoopLaunch');
		return;
	}
	`log("squadowner place" @ Place @ "squad slot" @ Strip.SquadIndex @ Parts[1],, 'CoopLaunch');
	Arrow.OnMouseEvent(class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, NoArgs);
}

// Kind 'Screen': a screen of one of the classes is on the stack. Kind 'Lineup': Squad Select is the top screen and
// its soldiers have walked up.
function StartWait(string Args, name Kind)
{
	local array<string> Parts, Names;
	local string ClassName;

	Parts = SplitString(Args, " ", true);
	Names = SplitString(Parts[0], ",", true);
	WaitClasses.Length = 0;
	foreach Names(ClassName)
	{
		WaitClasses.AddItem(name(ClassName));
	}
	WaitLeft = Parts.Length > 1 ? float(Parts[1]) : float(DEFAULT_WAIT_SECONDS);
	LastState = "";
	QuietSince = -1;
	Mode = Kind;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ Parts[0] @ "seconds=" $ int(WaitLeft),, 'CoopLaunch');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

function StartTagWait(string Text)
{
	WaitText = Text;
	StartWait("CoopHUDScreen 60", 'Tag');
}

// The co-op tag is drawn and its text (what a shot logs as "shot: drawn CoopTag on CoopHUDScreen: ...") holds WaitText.
function bool TagShows()
{
	local UIButton Button;

	foreach AllActors(class'UIButton', Button)
	{
		if (Button.MCName == 'CoopTag' && class'CoopDrawn'.static.Drawn(Button)
			&& InStr(class'CoopFormat'.static.PlainText(Button.Text), WaitText) != INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local UIScreen Screen, Top, Found;
	local name ClassName;
	local string Seen;
	local bool bMet;

	foreach `SCREENSTACK.Screens(Screen)
	{
		foreach WaitClasses(ClassName)
		{
			if (Found == none && Screen.IsA(ClassName))
			{
				Found = Screen;
			}
		}
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	Seen = "top=" $ ScreenName(Top) @ FlightState();
	if (Seen != LastState)
	{
		LastState = Seen;
		`log("wait" $ Locs(Mode) @ Seen,, 'CoopLaunch');
	}
	if (Mode == 'Lineup')
	{
		// alerts open over Squad Select as its soldiers line up (UISquadSelect.CheckForWalkupAlerts)
		ClearTop();
		bMet = Found != none && Found == `SCREENSTACK.GetCurrentScreen() && UISquadSelect(Found).bReceivedWalkupEvent;
	}
	else if (Mode == 'Top')
	{
		ClearTop();
		bMet = Found != none && Found == `SCREENSTACK.GetCurrentScreen();
	}
	else if (Mode == 'Tag')
	{
		ClearTop();
		bMet = TagShows();
	}
	else if (Mode == 'EndScreens')
	{
		bMet = XComHeadquartersGame(WorldInfo.Game) != none && !class'CoopDebrief'.default.bUnread
			&& !class'CoopDebrief'.default.bToShow && !class'CoopDebrief'.static.ScreensUp();
	}
	else if (Mode == 'Drawn' || Mode == 'Undrawn')
	{
		// a red screen or an alert over the screen hides it (the movie loses its focus), as it does in the shot
		ClearTop();
		Found = DrawnScreen();
		bMet = (Mode == 'Drawn') == (Found != none);
		// the comm link is gone only while no voice line plays or waits (between two lines it hides), and only once it
		// has stayed gone COMM_QUIET_SECONDS
		if (bMet && Mode == 'Undrawn' && WaitClasses.Find('UINarrativeCommLink') != INDEX_NONE && `PRESBASE != none
			&& `PRESBASE.m_kNarrativeUIMgr != none && `PRESBASE.m_kNarrativeUIMgr.AnyActiveConversations())
		{
			bMet = false;
		}
		if (Mode == 'Undrawn' && WaitClasses.Find('UINarrativeCommLink') != INDEX_NONE)
		{
			if (!bMet)
			{
				QuietSince = -1;
			}
			else
			{
				if (QuietSince < 0)
				{
					QuietSince = WorldInfo.RealTimeSeconds;
				}
				bMet = WorldInfo.RealTimeSeconds - QuietSince >= COMM_QUIET_SECONDS;
			}
		}
	}
	else
	{
		bMet = Found != none;
		if (!bMet)
		{
			ClearTop();
		}
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		if (bMet && Found != none)
		{
			`log("wait" $ Locs(Mode) @ "found=" $ Found.Class.Name,, 'CoopLaunch');
		}
		`log("wait" @ Mode @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// The first screen of one of the wait's classes that a movie draws (CoopContentTests.Drawn: what a shot of it shows).
function UIScreen DrawnScreen()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Screen;
	local name ClassName;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	foreach Pres.Get2DMovie().Screens(Screen)
	{
		foreach WaitClasses(ClassName)
		{
			if (Screen.IsA(ClassName) && class'CoopDrawn'.static.Drawn(Screen))
			{
				return Screen;
			}
		}
	}
	if (Pres.GetModalMovie() != none)
	{
		foreach Pres.GetModalMovie().Screens(Screen)
		{
			foreach WaitClasses(ClassName)
			{
				if (Screen.IsA(ClassName) && class'CoopDrawn'.static.Drawn(Screen))
				{
					return Screen;
				}
			}
		}
	}
	return none;
}

// Who runs the clock and what flies: the baton, the Geoscape's time scale (0: paused, a watcher's clock), the
// Avenger's destination, and the Skyranger's flight (its target, and "+squad" with the squad on board).
static function string FlightState()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Skyranger Skyranger;
	local XGGeoscape Geo;
	local string Text;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return "baton=" $ class'CoopFormat'.static.BoolStr(class'CoopSession'.default.bHasBaton) @ "off the Avenger";
	}
	XComHQ = `XCOMHQ;
	Geo = `GAME.GetGeoscape();
	Skyranger = XComGameState_Skyranger(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.SkyrangerRef.ObjectID));
	Text = "baton=" $ class'CoopFormat'.static.BoolStr(class'CoopSession'.default.bHasBaton)
		@ "timescale=" $ (Geo != none ? string(int(Geo.m_fTimeScale)) : "?")
		@ "destination=" $ XComHQ.SelectedDestination.ObjectID
		@ "avenger=" $ (XComHQ.IsCurrentlyInFlight() ? "flying" : "landed");
	if (Skyranger != none)
	{
		Text @= "skyranger=" $ (Skyranger.IsCurrentlyInFlight() ? "flying" : "landed") $ "->" $ Skyranger.TargetEntity.ObjectID
			$ (Skyranger.SquadOnBoard ? "+squad" : "");
	}
	return Text;
}

static function string RegionName(StateObjectReference RegionRef)
{
	local XComGameState_WorldRegion Region;

	Region = XComGameState_WorldRegion(`XCOMHISTORY.GetGameStateForObjectID(RegionRef.ObjectID));
	return Region != none ? string(Region.GetMyTemplateName()) : "none";
}

static function string ScreenName(UIScreen Screen)
{
	return Screen != none ? string(Screen.Class.Name) : "none";
}

// Debug red screens and alerts sit on top of the stack, where they take a click on the map. The red screens
// close; each alert goes as a player clicks it away, with its "not now" button where it has one.
static function ClearTop()
{
	local UIScreen Top;
	local UIAlert Alert;
	local int Tries;

	Top = `SCREENSTACK.GetCurrentScreen();
	for (Tries = 0; Tries < 10 && (UIRedScreen(Top) != none || UIAlert(Top) != none); Tries++)
	{
		Alert = UIAlert(Top);
		if (Alert == none)
		{
			`log("closing a red screen",, 'CoopLaunch');
			Top.CloseScreen();
		}
		else
		{
			`log("clicking away alert=" $ Alert.eAlertName,, 'CoopLaunch');
			if (Alert.CanBackOut())
			{
				Alert.OnCancelClicked(none);
			}
			else
			{
				Alert.OnConfirmClicked(none);
			}
		}
		Top = `SCREENSTACK.GetCurrentScreen();
	}
}

defaultproperties
{
	bAlwaysTick=true    // as the harness: a wait polls over a world the pause menu pauses
}
