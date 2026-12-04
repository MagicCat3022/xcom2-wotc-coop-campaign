//---------------------------------------------------------------------------------------
//  FILE:    CoopPlayersPanel.uc
//  PURPOSE: The player panel (main menu, Avenger, Geoscape), on CoopHUDScreen: every player by name, after their tag
//           (HOST, P2...) in their colour, their connection state (CoopRoster) and, on the Avenger, what they are
//           doing (CoopActivity) and who has control. It hides over the other screens, whose space it takes, and the
//           Players button hides and shows it (the choice is saved). On the Avenger the panel is a drawer docked
//           flush under the co-op bar (CoopBatonPanel), whose Players button it has (BarPlayers); on the main menu
//           and the Geoscape it has a button of its own. It also hides while this player follows another one.
//           The panel slides in and out (CoopMotion), so it sits in an unanchored clip of this anchored holder.
//---------------------------------------------------------------------------------------
class CoopPlayersPanel extends UIPanel;

const PANEL_W = 500;
const PANEL_Y = 250;           // the panel off the Avenger, with its own Players button
const ROW_H = 27;
const PLAYERS_BUTTON_Y = -36;  // the panel's own Players button, over its right end

var UIPanel Drawer;
var UIBGBox BG;
var UIText Header, Rows;
var UIButton PlayersButton;
var string PanelState;
var string BarPlayers;                 // the Players button's text on the co-op bar ("" = the bar shows none)
var int PlayerCount;
var bool bDocked;                      // the panel sits under the co-op bar, not at PANEL_Y
var string Shown;

simulated function CoopPlayersPanel InitPlayers()
{
	InitPanel('CoopHUDPanelHolder');
	AnchorTopRight();
	Place(false);
	Drawer = Spawn(class'UIPanel', self).InitPanel('CoopHUDPanel');
	BG = Spawn(class'UIBGBox', Drawer);
	BG.InitBG('CoopHUDBox', 0, 0, PANEL_W, 80, eUIState_Normal);
	Header = Spawn(class'UIText', Drawer);
	Header.InitText('CoopHUDHeader', "");
	Header.SetPosition(12, 6);
	Header.SetWidth(PANEL_W - 24);
	Rows = Spawn(class'UIText', Drawer);
	Rows.InitText('CoopHUDRows', "");
	Rows.SetPosition(12, 34);
	Rows.SetWidth(PANEL_W - 24);
	PlayersButton = Spawn(class'UIButton', self);
	PlayersButton.InitButton('CoopMenuPlayersButton', "", OnPlayersClicked);
	PlayersButton.OnSizeRealized = PlacePlayersButton;
	PlayersButton.SetY(PLAYERS_BUTTON_Y);
	Drawer.Hide();
	PlayersButton.Hide();
	return self;
}

// The panel's right end lines up with the co-op bar's (CoopBatonPanel); docked, its top is the bar's bottom.
simulated function Place(bool bDock)
{
	bDocked = bDock;
	SetPosition(-PANEL_W - class'CoopBatonPanel'.const.EdgeGap, bDock ? DockY() : PANEL_Y);
}

static function int DockY()
{
	return class'CoopBatonPanel'.const.PanelY + class'CoopBatonPanel'.const.PanelHeight;
}

// The height the docked drawer takes under the co-op bar, 0 while it does not show (CoopBatonPanel.BottomY).
static function int DockedHeight(Actor AnyActor)
{
	local CoopPlayersPanel Panel;

	foreach AnyActor.AllActors(class'CoopPlayersPanel', Panel)
	{
		if (Panel.bDocked && Panel.PanelState == "shown")
		{
			return int(Panel.BG.Height);
		}
	}
	return 0;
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

// Control changed hands (CoopBatonPanel.RefreshAll): every panel's rows say who has control at once, as the Control
// box does.
static function ControlChanged()
{
	local CoopPlayersPanel Panel;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopPlayersPanel', Panel)
	{
		Panel.ShowRows();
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
	ShowPlayers();
}

// The Players button's text, on the panel and on the co-op bar.
simulated function string PlayersText()
{
	return "Players (" $ PlayerCount $ ")";
}

// The panel with rows and a Players button show over CoopHUDScreen.PanelScreen; the panel itself only while the button
// has not hidden it. On the Avenger (not the Geoscape) the panel docks under the co-op bar and the bar has the button; a
// player who follows another has neither.
simulated function ShowPlayers()
{
	local UIScreen Top, Blocker;
	local CoopHostButton HostButton;
	local string Now;
	local bool bDock;

	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	bDock = Top != none && XComHeadquartersGame(WorldInfo.Game) != none && !Top.IsA('UIStrategyMap');
	if (Shown == "")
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
		Place(bDock);
	}
	PlayersButton.SetVisible(!bDock && (Now == "shown" || Now == "hidden by its button"));
	BarPlayers = (bDock && (Now == "shown" || Now == "hidden by its button")) ? PlayersText() : "";
	if (Now == "shown")
	{
		class'CoopMotion'.static.SlideIn(Drawer);
	}
	else if (Now == "hidden by its button" || Now == "none")
	{
		class'CoopMotion'.static.SlideOut(Drawer);
	}
	else
	{
		// a screen opens over it: the panel goes at once, with its Players button and the game's own Avenger HUD
		class'CoopMotion'.static.HideNow(Drawer);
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
	local CoopPlayersPanel Panel;

	class'CoopHUDSettings'.default.bPlayersHidden = !class'CoopHUDSettings'.default.bPlayersHidden;
	class'CoopHUDSettings'.static.StaticSaveConfig();
	`log("Players button pressed: panel" @ (class'CoopHUDSettings'.default.bPlayersHidden ? "hidden" : "shown"),, 'CoopHUD');
	foreach AnyActor.AllActors(class'CoopPlayersPanel', Panel)
	{
		Panel.ShowPlayers();
	}
}

// The Players button's text on the co-op bar, "" when the bar shows none.
static function string BarPlayersText(Actor AnyActor)
{
	local CoopPlayersPanel Panel;

	foreach AnyActor.AllActors(class'CoopPlayersPanel', Panel)
	{
		return Panel.BarPlayers;
	}
	return "";
}
