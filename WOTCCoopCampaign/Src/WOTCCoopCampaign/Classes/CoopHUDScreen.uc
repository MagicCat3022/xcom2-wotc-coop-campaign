//---------------------------------------------------------------------------------------
//  FILE:    CoopHUDScreen.uc
//  PURPOSE: The mod's always-on layer for co-op information, one per map:
//             - the player panel (main menu, Avenger, Geoscape): every player by name, after their tag (HOST, P2...)
//               in their colour, their connection state (CoopRoster) and, on the Avenger, what they are doing
//               (CoopActivity) and who has control. It hides over the other screens, whose space it takes, and the
//               Players button hides and shows it (the choice is saved). On the Avenger the panel is a drawer
//               docked flush under the co-op bar (CoopBatonPanel), whose Players button it has; on the main menu and
//               the Geoscape it has a button of its own; it also hides while this player follows another one;
//             - toasts (every map): a short banner when a player joins, leaves, reconnects or comes back; in a mission
//               in one spot above the turn banner, clear of the soldier the camera centres, the ability bar and the
//               shot HUD;
//             - in a mission, the turn banner (a few seconds; the turn stays on the game's second turn counter,
//               CoopTurnCounter) and under it what the player whose turn it is does (CoopPresence):
//               a line ("Ann is aiming at ... with ...") and their units' abilities as they use them
//               (CoopTurnBannerPanel), a marker in their colour on the tile under their cursor and a tag over the
//               soldier they selected;
//             - what this machine waits for (CoopStatusLine, CoopWaitPanel), every map but under the loading overlay;
//               in a mission the host's buttons that end a guest's wait (CoopDropWait);
//             - on the Avenger, the follow bar (CoopFollowBar) and the timer that sends this player's loadout lines and
//               puts the lines of the other players on the game's notices (CoopAvengerFeed).
//           Loaded into the 2D movie the way the game loads its message managers (UIMovie_2D.OnInit: InitScreen +
//           LoadScreen), not pushed on the screen stack: a pushed screen takes the focus and the screen under it
//           (the Avenger HUD) hides itself (UIScreen.bHideOnLoseFocus). So it never takes the focus and stays up
//           whatever screen opens. UIScreenListener_CoopHUD adds it, and on each screen event hides or shows the
//           panels at once (ScreensChanged): the pause menu pauses the world, and the timers here wait then.
//---------------------------------------------------------------------------------------
class CoopHUDScreen extends UIScreen config(CoopCampaign);

var config bool bHideDebugRedScreens;   // the game's debug red screens off (test copies a person plays)

const PANEL_W = 500;
const PANEL_Y = 250;           // the panel off the Avenger, with its own Players button
const HOST_GAP = 8;            // between the docked drawer and the Host address button under it
const ROW_H = 27;
const TOAST_W = 640;
const TOAST_W_LONG = 960;
const TOAST_LONG_CHARS = 48;   // a longer toast gets the wide box and a smaller font, to stay on one line
const TOAST_PANEL_GAP = 15;    // off a mission, between the toast's right end and the player list
const TOAST_Y = 190;           // off a mission
const TOAST_Y_MISSION = 108;   // in a mission: over the base game's SQUAD CONCEALED label (UI y 125-153), between its
                               // icon (to 110) and the turn banner (CoopTurnBannerPanel.BANNER_Y); the banner's column
                               // under it reaches the flag of the soldier the camera centres
const SQUAD_BUTTON_GAP = 6;    // between the squad view's last line and its first loadout button (the line's descenders)
const SQUAD_BUTTON_STEP = 38;  // the height one loadout button takes in the squad view
const SQUAD_PAD = 10;          // under the squad view's last line, inside its box
const SQUAD_FIT_ROOM = 8;      // the least room for the fit check: the last line's descenders reach up to 5 under the
                               // text's height, and the box's border is 3 high
const PLAYERS_BUTTON_Y = -36;  // the panel's own Players button, over its right end
const TOAST_SECONDS = 4.0;

var UIBGBox BG, ToastBG, SquadBG;
var UIText Header, Rows, ToastText, MarkerText, UnitTag, SquadText;
var string SquadShown, ToastNow;
var UIPanel MarkerDot;
var UIPanel PanelHolder, PlayerPanel, ToastHolder, ToastPanel;
var UIButton PlayersButton;
var string PanelState;
var string BarPlayers;                 // the Players button's text on the co-op bar ("" = the bar shows none)
var int PlayerCount;
var bool bDocked;                      // the panel sits under the co-op bar, not at PANEL_Y
var string Shown, LineShown, MarkerShown;
var float ToastUntil, FeedUntil;
var int NewsSlot;                      // the player whose news (CoopRoster.PlayerNews) the toast on screen is (-1: not news)
var string FeedShown;
var int FeedShownSlot;
var int PresenceTicks;
var int GeoTicks;                      // GeoTick calls on this map, for the test harness
var CoopTurnBannerPanel TurnBanner;
var CoopWaitPanel WaitPanel;
var array<UIButton> SquadButtons;      // the squad panel's loadout buttons, by squad slot (CoopSquadLend)
var array<int> SquadButtonUnits;       // the soldier of each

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

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	// the panel and the toast slide (CoopMotion) inside anchored holders
	PanelHolder = Spawn(class'UIPanel', self).InitPanel('CoopHUDPanelHolder');
	PanelHolder.AnchorTopRight();
	PlaceHolder(false);
	PlayerPanel = Spawn(class'UIPanel', PanelHolder).InitPanel('CoopHUDPanel');
	BG = Spawn(class'UIBGBox', PlayerPanel);
	BG.InitBG('CoopHUDBox', 0, 0, PANEL_W, 80, eUIState_Normal);
	Header = Spawn(class'UIText', PlayerPanel);
	Header.InitText('CoopHUDHeader', "");
	Header.SetPosition(12, 6);
	Header.SetWidth(PANEL_W - 24);
	Rows = Spawn(class'UIText', PlayerPanel);
	Rows.InitText('CoopHUDRows', "");
	Rows.SetPosition(12, 34);
	Rows.SetWidth(PANEL_W - 24);
	PlayersButton = Spawn(class'UIButton', PanelHolder);
	PlayersButton.InitButton('CoopMenuPlayersButton', "", OnPlayersClicked);
	PlayersButton.OnSizeRealized = PlacePlayersButton;
	PlayersButton.SetY(PLAYERS_BUTTON_Y);

	ToastHolder = Spawn(class'UIPanel', self).InitPanel('CoopToastHolder');
	ToastHolder.AnchorTopCenter();
	ToastHolder.SetY(class'CoopSession'.static.InTactical() ? TOAST_Y_MISSION : TOAST_Y);
	ToastPanel = Spawn(class'UIPanel', ToastHolder).InitPanel('CoopToastPanel');
	ToastBG = Spawn(class'UIBGBox', ToastPanel);
	ToastBG.InitBG('CoopToastBox', -TOAST_W / 2, 0, TOAST_W, 50, eUIState_Highlight);
	ToastText = Spawn(class'UIText', ToastPanel);
	ToastText.InitText('CoopToastText', "");
	ToastText.SetPosition(-TOAST_W / 2, 9);
	ToastText.SetWidth(TOAST_W);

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
	SquadBG = Spawn(class'UIBGBox', self);
	SquadBG.InitBG('CoopSquadBox', 40, 250, 560, 100, eUIState_Normal);
	SquadText = Spawn(class'UIText', self);
	SquadText.InitText('CoopSquadText', "");
	SquadText.SetPosition(54, 258);
	SquadText.SetWidth(532);
	SquadBG.Hide();
	SquadText.Hide();
	MarkerDot.Hide();
	MarkerText.Hide();
	UnitTag.Hide();
	WaitPanel = Spawn(class'CoopWaitPanel', self).InitWait();

	PlayerPanel.Hide();
	PlayersButton.Hide();
	ToastPanel.Hide();
	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	if (class'CoopSession'.static.InTactical())
	{
		ListenForAbilities();
		SetTimer(0.1f, true, nameof(PresenceTick));
	}
	else if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		SetTimer(0.1f, true, nameof(GeoTick));
		Spawn(class'CoopFollowBar', self).InitFollowBar();
		class'CoopAvengerFeed'.static.Init();
		class'CoopFollow'.static.Init();
	}
}

// The panel's right end lines up with the co-op bar's (CoopBatonPanel); docked, its top is the bar's bottom.
simulated function PlaceHolder(bool bDock)
{
	bDocked = bDock;
	PanelHolder.SetPosition(-PANEL_W - class'CoopBatonPanel'.const.EdgeGap, bDock ? DockY() : PANEL_Y);
}

static function int DockY()
{
	return class'CoopBatonPanel'.const.PanelY + class'CoopBatonPanel'.const.PanelHeight;
}

// The UI y where the Host address button stands: under the docked drawer while it shows, else under the bar.
static function int HostButtonY(Actor AnyActor)
{
	local CoopHUDScreen HUD;

	foreach AnyActor.AllActors(class'CoopHUDScreen', HUD)
	{
		if (HUD.bDocked && HUD.PanelState == "shown")
		{
			return DockY() + int(HUD.BG.Height) + HOST_GAP;
		}
	}
	return DockY() + HOST_GAP;
}

// The game's 'AbilityActivated' event on this map (the screen lives as long as the map), for CoopPresence's feed.
simulated function ListenForAbilities()
{
	local Object ThisObj;

	ThisObj = self;
	`XEVENTMGR.RegisterForEvent(ThisObj, 'AbilityActivated', OnAbilityActivated, ELD_OnStateSubmitted);
	`log("co-op HUD: listening for abilities to report",, 'CoopHUD');
}

function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name EventID, Object CallbackData)
{
	class'CoopPresence'.static.AbilityUsed(EventData, EventSource, GameState);
	return ELR_NoInterrupt;
}

// Ten times a second on the Avenger: a guest without control watches the host's Geoscape (CoopGeoWatch). It acts
// on the game, so it waits while the world is paused, as this screen's other timers do.
simulated function GeoTick()
{
	GeoTicks++;
	class'CoopGeoWatch'.static.GuestTick();
}

// Ten times a second in a mission: send our presence (4 times a second) and draw the other player's.
simulated function PresenceTick()
{
	local int Slot;
	local string Line, HexColor, Feed;
	local vector2D Screen2D, UIPos;
	local vector UnitLoc;
	local XGUnit Visualizer;
	local bool bOnScreen;

	PresenceTicks++;
	if (PresenceTicks % 3 == 0)
	{
		class'CoopPresence'.static.Tick();
	}
	// the feed: abilities the other player's units used, each for a few seconds
	if (FeedUntil > 0 && (WorldInfo.RealTimeSeconds >= FeedUntil || FeedShownSlot == class'CoopPresence'.default.LeftSlot))
	{
		FeedUntil = 0;
		FeedShown = "";
	}
	if (FeedUntil == 0 && class'CoopPresence'.static.TakeFeed(FeedShown, FeedShownSlot))
	{
		FeedUntil = WorldInfo.RealTimeSeconds + 4.0;
		`log("feed shown:" @ FeedShown,, 'CoopHUD');
	}
	if (!class'CoopPresence'.static.Current(Slot))
	{
		HidePresence(FeedShown);
		return;
	}
	HexColor = class'CoopUnitFlag'.static.OwnerColor(Slot);
	Line = class'CoopPresence'.static.Line();
	Feed = FeedShown;
	SetLine(Line, Feed, HexColor);

	// the marker on the tile under the other player's cursor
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

simulated function SetLine(string Line, string Feed, string HexColor)
{
	if ((Line $ Feed) == LineShown)
	{
		return;
	}
	LineShown = Line $ Feed;
	TurnBanner.SetPresence(Line, Feed, HexColor);
	if (Line != "" || Feed != "")
	{
		`log("presence line:" @ Line $ (Feed != "" ? " / " $ Feed : ""),, 'CoopHUD');
	}
}

simulated function HidePresence(string Feed)
{
	MarkerDot.Hide();
	MarkerText.Hide();
	UnitTag.Hide();
	MarkerShown = "";
	SetLine("", Feed, "FFFFFF");
}

// Where the panel belongs: the main menu and the Avenger. In a mission the turn banner says whose turn it is.
simulated function bool PanelWanted()
{
	return !class'CoopSession'.static.InTactical()
		&& (class'CoopSession'.static.IsConnected() || class'CoopLink'.default.bReconnecting || class'CoopMenu'.static.IsHosting());
}

static function string StateColor(int PState)
{
	switch (PState)
	{
	case class'CoopRoster'.const.PS_CONNECTED:    return "53B45E";
	case class'CoopRoster'.const.PS_RECONNECTING: return "FDCE2B";
	case class'CoopRoster'.const.PS_LOADING:      return "9ACBCB";
	case class'CoopRoster'.const.PS_LEFT:         return "BF1E2E";
	}
	return "828282";
}

simulated function Refresh()
{
	ShowNextToast();
	ShowStatus();
	if (class'CoopSession'.static.InTactical())
	{
		class'CoopTurnCounter'.static.Apply();
	}
	else if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		class'CoopBarracksTags'.static.Decorate();
		ShowSquadView();
		class'CoopAvengerFeed'.static.Tick(WorldInfo.RealTimeSeconds);
		class'CoopAvengerFeed'.static.ShowWaiting();
	}
	ShowRows();
}

// Control changed hands (CoopBatonPanel.RefreshAll): every panel's rows say who has control at once, as the Control
// box does.
static function ControlChanged()
{
	local CoopHUDScreen HUD;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopHUDScreen', HUD)
	{
		HUD.ShowRows();
	}
}

// The rows are built with if/else only: with nested string ternaries the local row came out without its state
// and the others without their activity (avengerfeed 2026-11-18, compiled by the SDK's UCC).
simulated function ShowRows()
{
	local string S, Plain, Line, StateText, Activity, NameText;
	local int Slot, Count, Players, PState, MySlot, ControlSlot;

	if (PanelWanted())
	{
		MySlot = class'CoopRoster'.static.MySlot();
		ControlSlot = XComHeadquartersGame(WorldInfo.Game) != none ? class'CoopActivity'.static.ControlSlot() : -1;
		for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
		{
			PState = class'CoopRoster'.static.StateOf(Slot);
			if (Slot == MySlot)
			{
				PState = class'CoopRoster'.const.PS_CONNECTED;
			}
			if (PState == class'CoopRoster'.const.PS_NONE)
			{
				continue;
			}
			StateText = class'CoopRoster'.static.StateText(PState);
			// what this guest sees of the host while the host builds a mission or the guest reconnects
			if (class'CoopRoster'.static.GuestSide() && Slot == class'XComGameState_CoopCampaign'.const.SLOT_HOST
				&& class'CoopLink'.default.bReconnecting)
			{
				PState = class'CoopRoster'.const.PS_RECONNECTING;
				if (class'CoopMissionLoading'.default.bActive)
				{
					StateText = class'CoopMissionLoading'.default.bReturn ? "loading the Avenger" : "building the mission";
				}
				else
				{
					StateText = "reconnecting";
				}
			}
			Activity = "";
			if (PState == class'CoopRoster'.const.PS_CONNECTED)
			{
				if (Slot == MySlot)
				{
					Activity = class'CoopActivity'.default.LocalShown;
				}
				else
				{
					Activity = class'CoopActivity'.static.TextOf(Slot);
				}
			}
			NameText = class'CoopRoster'.static.ShortName(Slot);
			if (Slot == MySlot)
			{
				NameText = NameText $ " (you)";
			}
			Line = "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'><b>" $ class'CoopUnitFlag'.static.OwnerLabel(Slot)
				$ "</b></font>  <font color='#FFFFFF'>" $ NameText $ "</font>  <font size='16' color='#" $ StateColor(PState) $ "'>"
				$ StateText $ "</font>";
			if (Slot == ControlSlot)
			{
				Line = Line $ "  <font size='16' color='#9ACBCB'>has control</font>";
			}
			if (Activity != "")
			{
				Line = Line $ "<br/><font size='16' color='#BFBFBF'>     " $ Activity $ "</font>";
				Count++;
			}
			if (S != "")
			{
				S = S $ "<br/>";
				Plain = Plain $ " | ";
			}
			S = S $ Line;
			Plain = Plain $ class'CoopUnitFlag'.static.OwnerLabel(Slot) $ " " $ NameText $ " " $ StateText;
			if (Slot == ControlSlot)
			{
				Plain = Plain $ " has control";
			}
			if (Activity != "")
			{
				Plain = Plain $ " - " $ Activity;
			}
			Count++;
			Players++;
		}
	}
	if (S != Shown)
	{
		Shown = S;
		if (S != "")
		{
			Header.SetHTMLText("<font size='16' color='#9ACBCB'><b>CO-OP PLAYERS</b></font>");
			Rows.SetHTMLText("<font size='19'>" $ S $ "</font>");
			BG.SetHeight(44 + Count * ROW_H);
			PlayerCount = Players;
			PlayersButton.SetText(PlayersText());
			`log("co-op HUD rows:" @ Plain,, 'CoopHUD');
		}
	}
	ShowPlayers(S != "");
}

// The Players button's text, on the panel and on the co-op bar.
simulated function string PlayersText()
{
	return "Players (" $ PlayerCount $ ")";
}

// The screens the co-op panels show over: the Avenger (its HUD and room grid), the Geoscape and the main menu.
// Every other screen fills the space the panels take.
static function bool ShowsOver(class<UIScreen> Top)
{
	return ClassIsChildOf(Top, class'UIAvengerHUD') || ClassIsChildOf(Top, class'UIFacilityGrid')
		|| ClassIsChildOf(Top, class'UIStrategyMap') || ClassIsChildOf(Top, class'UIShell');
}

// The screen the co-op panels (the player panel and the Players button of the co-op bar) show over: the top screen,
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

// A screen opened, closed, took or lost the focus (UIScreenListener_CoopHUD): the panels hide or show at once, also
// while the world is paused. Visibility only; the rows, the toasts and the follow camera wait for the timers.
static function ScreensChanged(UIScreen Screen)
{
	local CoopHUDScreen HUD;
	local CoopBatonPanel Baton;

	foreach Screen.AllActors(class'CoopHUDScreen', HUD)
	{
		HUD.ShowPlayers(HUD.Shown != "");
		if (XComHeadquartersGame(HUD.WorldInfo.Game) != none)
		{
			HUD.ShowSquadView();
		}
	}
	foreach Screen.AllActors(class'CoopBatonPanel', Baton)
	{
		Baton.Refresh();
	}
}

// The panel with rows and a Players button show over PanelScreen; the panel itself only while the button has not
// hidden it. On the Avenger (not the Geoscape) the panel docks under the co-op bar and the bar has the button; a
// player who follows another has neither.
simulated function ShowPlayers(bool bRows)
{
	local UIScreen Top, Blocker;
	local CoopHostButton HostButton;
	local string Now;
	local bool bDock;

	Top = PanelScreen(Movie.Pres.ScreenStack);
	bDock = Top != none && XComHeadquartersGame(WorldInfo.Game) != none && !Top.IsA('UIStrategyMap');
	if (!bRows)
	{
		Now = "none";
	}
	else if (bDock && class'CoopFollow'.static.IsFollowing())
	{
		Now = "hidden while following";
	}
	else if (Top != none)
	{
		Now = class'CoopHUDSettings'.default.bPlayersHidden ? "hidden by its button" : "shown";
	}
	else if (class'CoopMissionLoading'.default.bActive)
	{
		Now = "hidden while loading";
	}
	else
	{
		Blocker = class'CoopMissionLoading'.static.TopScreen(Movie.Pres.ScreenStack);
		Now = "hidden over" @ (Blocker == none ? "no screen" : string(Blocker.Class.Name));
	}
	if (bDock != bDocked && Top != none)
	{
		PlaceHolder(bDock);
	}
	PlayersButton.SetVisible(!bDock && (Now == "shown" || Now == "hidden by its button"));
	BarPlayers = (bDock && (Now == "shown" || Now == "hidden by its button")) ? PlayersText() : "";
	if (Now == "shown")
	{
		class'CoopMotion'.static.SlideIn(PlayerPanel);
	}
	else if (Now == "hidden by its button" || Now == "none")
	{
		class'CoopMotion'.static.SlideOut(PlayerPanel);
	}
	else
	{
		// a screen opens over it: the panel goes at once, with its Players button and the game's own Avenger HUD
		class'CoopMotion'.static.HideNow(PlayerPanel);
	}
	if (Now != PanelState)
	{
		PanelState = Now;
		`log("player panel:" @ Now,, 'CoopHUD');
	}
	foreach AllActors(class'CoopHostButton', HostButton)
	{
		HostButton.Refresh();    // it stands under the drawer: not for up to a second under it as the drawer slides in
	}
}

simulated function PlacePlayersButton()
{
	PlayersButton.SetX(PANEL_W - PlayersButton.Width);
}

simulated function OnPlayersClicked(UIButton Button)
{
	TogglePlayers(self);
}

// The Players button, on the panel or on the co-op bar: the panel hides or shows.
static function TogglePlayers(Actor AnyActor)
{
	local CoopHUDScreen HUD;

	class'CoopHUDSettings'.default.bPlayersHidden = !class'CoopHUDSettings'.default.bPlayersHidden;
	class'CoopHUDSettings'.static.StaticSaveConfig();
	`log("Players button pressed: panel" @ (class'CoopHUDSettings'.default.bPlayersHidden ? "hidden" : "shown"),, 'CoopHUD');
	foreach AnyActor.AllActors(class'CoopHUDScreen', HUD)
	{
		HUD.ShowPlayers(HUD.Shown != "");
	}
}

// The Players button's text on the co-op bar, "" when the bar shows none.
static function string BarPlayersText(Actor AnyActor)
{
	local CoopHUDScreen HUD;

	foreach AnyActor.AllActors(class'CoopHUDScreen', HUD)
	{
		return HUD.BarPlayers;
	}
	return "";
}

// A guest on the Avenger while the host picks the squad (CoopSquadView): the mission and the squad so far, over the
// screens the other panels show over. Each of the guest's own soldiers in the squad has a button that opens its loadout
// (CoopSquadLend), except on the Geoscape and while this player follows another.
simulated function ShowSquadView()
{
	local array<string> Parts;
	local array<int> Own;
	local UIScreen Top;
	local UIButton Button;
	local string S, Key;
	local int i, Buttons;

	S = "";
	Buttons = 0;
	Top = PanelScreen(Movie.Pres.ScreenStack);
	if (class'CoopRoster'.static.GuestSide() && Top != none)
	{
		S = class'CoopSquadView'.static.Current();
	}
	if (S != "" && !Top.IsA('UIStrategyMap') && !class'CoopFollow'.static.IsFollowing())
	{
		Own = class'CoopSquadLend'.static.OwnSquadSoldiers();
	}
	Key = S;
	for (i = 0; i < Own.Length; i++)
	{
		Key $= "#" $ Own[i];
	}
	if (Key == SquadShown)
	{
		return;
	}
	SquadShown = Key;
	for (i = 0; i < SquadButtons.Length; i++)
	{
		if (SquadButtons[i] != none)
		{
			SquadButtons[i].Hide();
		}
		SquadButtonUnits[i] = 0;
	}
	if (S == "")
	{
		SquadBG.Hide();
		SquadText.Hide();
		return;
	}
	ParseStringIntoArray(S, Parts, "|", false);
	S = "<font size='16' color='#9ACBCB'><b>" $ Caps(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
		$ " IS PICKING THE SQUAD</b></font><br/><font size='20' color='#FFFFFF'><b>" $ Parts[0] $ "</b></font>";
	for (i = 1; i < Parts.Length; i++)
	{
		S $= "<br/><font size='18' color='#E0E0E0'>" $ Parts[i] $ "</font>";
	}
	for (i = 0; i < Own.Length; i++)
	{
		if (Own[i] <= 0)
		{
			continue;
		}
		Button = SquadButton(i);
		Button.SetText("Change" @ class'CoopActivity'.static.SoldierWork(Own[i], class'CoopActivity'.const.WORK_LOADOUT));
		Button.Show();
		SquadButtonUnits[i] = Own[i];
		Buttons++;
	}
	SquadText.SetHTMLText(S, FitSquadBox);
	FitSquadBox();
	SquadBG.Show();
	SquadText.Show();
	`log("squad view shown:" @ Repl(Key, "|", " / ") @ "loadout buttons=" $ Buttons,, 'CoopHUD');
}

// The loadout button of squad slot i (the harness clicks it by name: "@clickui CoopSquadLoadout3" for slot 3).
simulated function UIButton SquadButton(int i)
{
	if (i >= SquadButtons.Length)
	{
		SquadButtons.Length = i + 1;
		SquadButtonUnits.Length = i + 1;
	}
	if (SquadButtons[i] == none)
	{
		SquadButtons[i] = Spawn(class'UIButton', self);
		SquadButtons[i].InitButton(name("CoopSquadLoadout" $ (i + 1)), "", OnSquadLoadoutClicked);
	}
	return SquadButtons[i];
}

// A guest's loadout of its own soldier, as Squad Select's loadout button opens it on the host. Its screen asks for
// control (CoopEditGate), which the host in Squad Select lends (CoopSquadLend).
simulated function OnSquadLoadoutClicked(UIButton Button)
{
	local StateObjectReference UnitRef;
	local int i;

	i = SquadButtons.Find(Button);
	if (i == INDEX_NONE || SquadButtonUnits[i] <= 0 || `HQPRES == none)
	{
		return;
	}
	UnitRef.ObjectID = SquadButtonUnits[i];
	`log("squad view: loadout of soldier" @ UnitRef.ObjectID @ "opened",, 'CoopHUD');
	`HQPRES.UIArmory_Loadout(UnitRef);
}

// The squad view's loadout buttons stand under its text's last line, and its box ends under the last button, however
// many lines the text has.
simulated function FitSquadBox()
{
	local float Bottom;
	local int i, Count;

	Bottom = SquadText.Y + SquadText.Height;
	for (i = 0; i < SquadButtons.Length; i++)
	{
		if (SquadButtonUnits[i] > 0)
		{
			SquadButtons[i].SetPosition(54, Bottom + Count * SQUAD_BUTTON_STEP + SQUAD_BUTTON_GAP);
			Count++;
		}
	}
	SquadBG.SetHeight(SquadBoxBottom(int(Bottom), Count) - SquadBG.Y);
}

// The UI y where the squad view's box ends: its text ends at TextBottom, and each of Buttons loadout buttons takes a step.
static function int SquadBoxBottom(int TextBottom, int Buttons)
{
	return TextBottom + Buttons * SQUAD_BUTTON_STEP + SQUAD_PAD;
}

// "fits" while the squad view's last line, its descenders too, ends above its box's border; else where each ends. For
// the shots (CoopContentTests.LogDrawnControls).
simulated function string SquadFitText()
{
	if (!SquadText.TextSizeRealized)
	{
		return "the text has no size yet";
	}
	if (SquadText.Y + SquadText.Height + SQUAD_FIT_ROOM > SquadBG.Y + SquadBG.Height)
	{
		return "the text ends at" @ int(SquadText.Y + SquadText.Height) $ ", less than" @ SQUAD_FIT_ROOM
			@ "above the box's end at" @ int(SquadBG.Y + SquadBG.Height);
	}
	return "fits";
}

// The wait box: what this machine waits for. Not under the loading overlay (CoopLoadingScreen), which says it there.
simulated function ShowStatus()
{
	local string S;

	S = class'CoopStatusLine'.static.Text();
	class'CoopStatusLine'.static.LogChange(S);
	if (class'CoopMissionLoading'.default.bActive && !class'CoopSession'.static.InTactical())
	{
		S = "";
	}
	WaitPanel.ShowLines(S, TurnBanner != none ? TurnBanner.BottomY() : class'CoopWaitPanel'.const.STATUS_Y);
}

// The toast's box on screen, "UI y TOP to BOTTOM, x LEFT to RIGHT of the centre", for the shots
// (CoopContentTests.LogDrawnControls).
simulated function string ToastBoxText()
{
	local int Top;

	Top = int(ToastHolder.Y + ToastPanel.Y + ToastBG.Y);
	return "UI y" @ Top @ "to" @ Top + int(ToastBG.Height) $ ", x" @ int(ToastBG.X) @ "to" @ int(ToastBG.X + ToastBG.Width)
		@ "of the centre";
}

// A toast's Flash HTML. A player's name in Text shows as written, its "<" and "&" too.
static function string ToastHtml(string Text, bool bLong)
{
	return "<p align='CENTER'><font size='" $ (bLong ? 20 : 24) $ "' color='#FFFFFF'><b>" $ class'CoopChat'.static.Escape(Text) $ "</b></font></p>";
}

// One toast at a time, each for TOAST_SECONDS; it slides out, and the next one slides in at the next refresh. A player's
// news (CoopRoster.PlayerNews) replaces the toast on screen at once, and its text changes in place. Another player's news
// on screen keeps its time.
simulated function ShowNextToast()
{
	local string Text;
	local bool bLong;
	local int W, X;

	if (ToastUntil > 0 && WorldInfo.RealTimeSeconds < ToastUntil)
	{
		if (class'CoopRoster'.default.Toasts.Length == 0 || !class'CoopRoster'.default.Toasts[0].bNews
			|| (NewsSlot != -1 && NewsSlot != class'CoopRoster'.default.Toasts[0].Slot))
		{
			return;
		}
	}
	else if (ToastUntil > 0)
	{
		ToastUntil = 0;
		class'CoopMotion'.static.SlideOut(ToastPanel);
		return;
	}
	if (class'CoopRoster'.default.Toasts.Length == 0)
	{
		return;
	}
	Text = class'CoopRoster'.default.Toasts[0].Text;
	NewsSlot = class'CoopRoster'.default.Toasts[0].bNews ? class'CoopRoster'.default.Toasts[0].Slot : -1;
	class'CoopRoster'.default.Toasts.Remove(0, 1);
	bLong = Len(Text) > TOAST_LONG_CHARS;
	W = bLong ? TOAST_W_LONG : TOAST_W;
	X = -W / 2;
	if (!class'CoopSession'.static.InTactical())
	{
		// off a mission the player list hangs at the top right, level with the toast: the toast's right end stays left of it
		X = Min(X, class'UIMovie'.default.UI_RES_X / 2 - PANEL_W - class'CoopBatonPanel'.const.EdgeGap - TOAST_PANEL_GAP - W);
	}
	ToastBG.SetSize(W, 50);
	ToastBG.SetX(X);
	ToastText.SetWidth(W);
	ToastText.SetPosition(X, bLong ? 12 : 9);
	ToastText.SetHTMLText(ToastHtml(Text, bLong));
	class'CoopMotion'.static.SlideIn(ToastPanel);
	ToastUntil = WorldInfo.RealTimeSeconds + TOAST_SECONDS;
	ToastNow = Text;
	`log("toast shown:" @ Text,, 'CoopHUD');
}

// The toast on screen now ("" = none), for the test harness.
static function string ToastShown(Actor AnyActor)
{
	local CoopHUDScreen HUD;

	foreach AnyActor.AllActors(class'CoopHUDScreen', HUD)
	{
		if (HUD.ToastUntil > 0 && HUD.WorldInfo.RealTimeSeconds < HUD.ToastUntil)
		{
			return HUD.ToastNow;
		}
	}
	return "";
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
