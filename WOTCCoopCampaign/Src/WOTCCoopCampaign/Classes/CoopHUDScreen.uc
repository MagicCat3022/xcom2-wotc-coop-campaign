//---------------------------------------------------------------------------------------
//  FILE:    CoopHUDScreen.uc
//  PURPOSE: The mod's always-on layer for co-op information, one per map. It holds the panels, spawned in the order
//           that fixes their Flash depth, and what is not a panel of its own:
//             - the co-op tag and its panel (CoopPlayersPanel: main menu, Avenger, Geoscape);
//             - toasts (CoopToastPanel, every map);
//             - in a mission, the turn banner and under it what the player whose turn it is does (CoopTurnBannerPanel;
//               the turn itself stays on the game's second turn counter, CoopTurnCounter), and here a marker in their
//               colour on the tile under their cursor and a tag over the soldier they selected (CoopPresence);
//             - what this machine waits for (CoopStatusLine, CoopWaitPanel), every map but under the loading overlay;
//               in a mission the host's buttons that end a guest's wait (CoopDropWait);
//             - on the Avenger, the squad view of a guest (CoopSquadPanel), the follow bar (CoopFollowBar) and the timer
//               that sends this player's loadout lines and puts the lines of the other players on the game's notices
//               (CoopAvengerFeed).
//           Loaded into the 2D movie the way the game loads its message managers (UIMovie_2D.OnInit: InitScreen +
//           LoadScreen), not pushed on the screen stack: a pushed screen takes the focus and the screen under it
//           (the Avenger HUD) hides itself (UIScreen.bHideOnLoseFocus). So it never takes the focus and stays up
//           whatever screen opens. UIScreenListener_CoopHUD adds it, and on each screen event hides or shows the
//           panels at once (ScreensChanged): the pause menu pauses the world, and the timers here wait then.
//---------------------------------------------------------------------------------------
class CoopHUDScreen extends UIScreen config(CoopCampaign);

var config bool bHideDebugRedScreens;   // the game's debug red screens off (test copies a person plays)

var UIText MarkerText, UnitTag;
var UIPanel MarkerDot;
var string MarkerShown;
var int GeoTicks;                      // GeoTick calls on this map, for the test harness
var CoopPlayersPanel Players;
var CoopToastPanel Toast;
var CoopTurnBannerPanel TurnBanner;
var CoopSquadPanel Squad;
var CoopWaitPanel WaitPanel;

static function Ensure()
{
	local XComPresentationLayerBase Pres;
	local CoopHUDScreen HUD;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.Get2DMovie() == none || !Pres.Get2DMovie().bIsInited || !Pres.IsPresentationLayerReady()
		|| !class'CoopMissionLoading'.static.MapSettled())
	{
		return;    // not ready yet: a screen loaded now never shows (CoopMissionLoading.Show); CoopLink's timer tries again
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopHUDScreen', HUD)
	{
		return;
	}
	HUD = Pres.Spawn(class'CoopHUDScreen', Pres);
	HUD.InitScreen(XComPlayerController(Pres.Owner), Pres.Get2DMovie());
	Pres.Get2DMovie().LoadScreen(HUD);
	`log("co-op HUD loaded on" @ class'WorldInfo'.static.GetWorldInfo().GetMapName(),, 'CoopHUD');
	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) != none)
	{
		class'CoopHeadquartersInput'.static.LogInput(XComPlayerController(Pres.Owner));
	}
	// the map this game loaded is up; the main menu is no load's end, only where a guest's trips start
	if (XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_LOADING);
	}
	// a guest on the Avenger or in a mission: the map it loaded is up (the host's panel stops saying "loading").
	// Back from a mission, the summary reads the host's campaign first: the host holds its later frames until then.
	if (class'CoopRoster'.static.GuestSide() && XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		class'CoopDebrief'.static.GuestOnAvenger();
		class'CoopRoster'.static.GuestLoading(false);
		class'CoopResync'.static.GuestLoaded();
	}
}

// The panels spawn in the order of their Flash depth: a later one draws over an earlier one.
simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	Players = Spawn(class'CoopPlayersPanel', self).InitPlayers();
	Toast = Spawn(class'CoopToastPanel', self).InitToast();
	if (class'CoopSession'.static.InTactical())
	{
		TurnBanner = Spawn(class'CoopTurnBannerPanel', self).InitBanner();
	}
	MarkerDot = Spawn(class'UIPanel', self).InitPanel('CoopMarkerDot', class'UIUtilities_Controls'.const.MC_GenericPixel);
	MarkerDot.SetSize(16, 16);
	MarkerText = Spawn(class'UIText', self);
	MarkerText.InitText('CoopMarkerText', "");
	MarkerText.SetWidth(300);
	UnitTag = Spawn(class'UIText', self);
	UnitTag.InitText('CoopUnitTag', "");
	UnitTag.SetWidth(300);
	Squad = Spawn(class'CoopSquadPanel', self).InitSquad();
	MarkerDot.Hide();
	MarkerText.Hide();
	UnitTag.Hide();
	WaitPanel = Spawn(class'CoopWaitPanel', self).InitWait();

	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	if (!class'CoopSession'.static.InTactical() && XComHeadquartersGame(WorldInfo.Game) != none)
	{
		SetTimer(0.1f, true, nameof(GeoTick));
		Spawn(class'CoopFollowBar', self).InitFollowBar();
		class'CoopAvengerFeed'.static.Init();
		class'CoopFollow'.static.Init();
	}
}

// Ten times a second on the Avenger: a guest without control watches the host's Geoscape (CoopGeoWatch). It acts
// on the game, so it waits while the world is paused, as this screen's other timers do.
simulated function GeoTick()
{
	GeoTicks++;
	class'CoopGeoWatch'.static.GuestTick();
}

// CoopTurnBannerPanel.PresenceTick: the marker on the tile under the other player's cursor, in their colour, and the tag
// over the soldier they selected.
simulated function ShowMarkers(int Slot, string HexColor)
{
	local vector2D Screen2D, UIPos;
	local vector UnitLoc;
	local XGUnit Visualizer;
	local bool bOnScreen;

	bOnScreen = class'UIUtilities'.static.IsOnScreen(class'CoopPresence'.default.PresCursor, Screen2D, 0, 0);
	if (bOnScreen)
	{
		UIPos = Movie.ConvertNormalizedScreenCoordsToUICoords(Screen2D.X, Screen2D.Y, false);
		MarkerDot.SetColor("0x" $ HexColor);
		MarkerDot.SetPosition(UIPos.X - 8, UIPos.Y - 8);
		MarkerText.SetPosition(UIPos.X - 150, UIPos.Y - 40);
		if (MarkerShown != class'CoopRoster'.static.ShortName(Slot))
		{
			MarkerShown = class'CoopRoster'.static.ShortName(Slot);
			MarkerText.SetHTMLText("<p align='CENTER'><font size='18' color='#" $ HexColor $ "'><b>" $ MarkerShown $ "</b></font></p>");
			`log("presence marker of player" @ Slot @ "on screen at" @ int(UIPos.X) $ "," $ int(UIPos.Y),, 'CoopHUD');
		}
		MarkerDot.Show();
		MarkerText.Show();
	}
	else
	{
		MarkerDot.Hide();
		MarkerText.Hide();
	}

	// the tag over the soldier they selected
	Visualizer = XGUnit(`XCOMHISTORY.GetVisualizer(class'CoopPresence'.default.PresUnit));
	if (Visualizer != none && Visualizer.GetPawn() != none)
	{
		UnitLoc = Visualizer.GetPawn().Location;
		UnitLoc.Z += 120;
		if (class'UIUtilities'.static.IsOnScreen(UnitLoc, Screen2D, 0, 0))
		{
			UIPos = Movie.ConvertNormalizedScreenCoordsToUICoords(Screen2D.X, Screen2D.Y, false);
			UnitTag.SetPosition(UIPos.X - 150, UIPos.Y - 20);
			UnitTag.SetHTMLText("<p align='CENTER'><font size='16' color='#" $ HexColor $ "'><b>SELECTED BY "
				$ class'CoopChat'.static.Escape(Caps(class'CoopRoster'.static.ShortName(Slot))) $ "</b></font></p>");
			UnitTag.Show();
			return;
		}
	}
	UnitTag.Hide();
}

simulated function HideMarkers()
{
	MarkerDot.Hide();
	MarkerText.Hide();
	UnitTag.Hide();
	MarkerShown = "";
}

simulated function Refresh()
{
	Toast.Refresh();
	WaitPanel.Refresh();
	if (class'CoopSession'.static.InTactical())
	{
		class'CoopTurnBanner'.static.ShowDeferred();
		class'CoopTurnCounter'.static.Apply();
	}
	else if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		class'CoopBarracksTags'.static.Decorate();
		Squad.ShowSquadView();
		class'CoopAvengerFeed'.static.Tick(WorldInfo.RealTimeSeconds);
		class'CoopAvengerFeed'.static.ShowWaiting();
	}
	Players.ShowRows();
}

// The screens the co-op panels show over: the Avenger (its HUD and room grid), the Geoscape and the main menu.
// Every other screen fills the space the panels take.
static function bool ShowsOver(class<UIScreen> Top)
{
	return ClassIsChildOf(Top, class'UIAvengerHUD') || ClassIsChildOf(Top, class'UIFacilityGrid')
		|| ClassIsChildOf(Top, class'UIStrategyMap') || ClassIsChildOf(Top, class'UIShell');
}

// The screen the co-op tag, panel and Host co-op button show over: the top screen,
// mouse guards and debug red screens not counted, when ShowsOver accepts it; none under the loading overlay.
static function UIScreen PanelScreen(UIScreenStack Stack)
{
	local UIScreen Top;

	if (class'CoopMissionLoading'.default.bActive)
	{
		return none;
	}
	Top = class'CoopMissionLoading'.static.TopScreen(Stack);
	if (Top == none || !ShowsOver(Top.Class))
	{
		return none;
	}
	return Top;
}

// A screen opened, closed, took or lost the focus (UIScreenListener_CoopHUD): the tag and panel hide or show at once, also
// while the world is paused, and their rows follow the screen (Follow shows over the Avenger's rooms only). The toasts and
// the follow camera wait for the timers.
static function ScreensChanged(UIScreen Screen)
{
	local CoopHUDScreen HUD;

	foreach Screen.AllActors(class'CoopHUDScreen', HUD)
	{
		HUD.Players.ShowRows();
		if (XComHeadquartersGame(HUD.WorldInfo.Game) != none)
		{
			HUD.Squad.ShowSquadView();
		}
	}
}

// A base-game UI sound event, such as "Play_MenuSelect". The log line is what the lab tests see of it.
static function PlayUISound(string Event)
{
	`SOUNDMGR.PlaySoundEvent(Event);
	`log("sound:" @ Event,, 'CoopHUD');
}

defaultproperties
{
	InputState = eInputState_None;
	bHideOnLoseFocus = false;
	// the wait box's buttons (CoopWaitPanel): this screen is never focused (it is not on the screen stack), and the
	// movie passes mouse events only to a focused screen or one with this flag (UIMovie.FlashRaiseMouseEvent)
	bProcessMouseEventsIfNotFocused = true;
}
