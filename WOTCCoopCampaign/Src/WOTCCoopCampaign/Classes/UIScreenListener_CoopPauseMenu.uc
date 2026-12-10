//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopPauseMenu.uc
//  PURPOSE: The pause menu pauses only when not IsMultiplayerGame() (UIPauseMenu.InitScreen);
//           on the Avenger of a co-op campaign it pauses as in single player (CoopRules): the pause holds the world
//           still before the menu's exits leave the Avenger (CoopDeparture). A mission runs on under the menu, as in
//           the base game's multiplayer: a paused machine shows no frame of the other players' actions, and the host
//           waits for its show of each one (CoopSharedTurn). Closing the menu unpauses in the base code either way. A
//           paused copy keeps receiving network data.
//           Exit to Main Menu and Quit to Desktop tell the other players first (CoopLeaving): the menu's question
//           (UIDialogueBox.AddDialog) is in the dialog box's data when its push takes the focus from the top screen,
//           and the listener hooks the player's answer there. The top screen is the menu, or a screen the stack keeps
//           above every other (UIScreenStack.ForceStackOrder: a debug red screen), so the listener watches every
//           screen. The exit closes the connection 0.15 s after the answer (UIPauseMenu.ExitGameDialogueCallback),
//           time for the word to leave; the quit ends the game in the same call, so the listener holds it for
//           QUIT_DELAY.
//           The exit also ends a join that this game started away from the main menu and the host has not answered,
//           in a co-op campaign or not (OnExitAnswer): that join shows no join screen, so it has no Cancel.
//           Restart Mission (the menu's question) closes the host's server first, as a mission launch does
//           (CoopLink.HostCloseForRestart): a mission built with a connection open has no aliens. A restart while this
//           machine watches another player's turn leaves the replay first (CoopTacticalRuleset.LeaveReplayForRestart).
//           A load from the menu's Load screen (UILoadGame's "lost progress" question) is announced to the partners
//           first (CoopHeartbeat) and held for QUIT_DELAY. A host tells its guests that it loads a save
//           (CoopLeaving.KIND_LOAD) and closes its server right before the load starts (CoopLink.HostCloseForLoad):
//           the guests rejoin once the save has loaded, as after the host's Exit to Main Menu. A load that does not
//           start (the player cancels the version or DLC question, refuses an out-of-date save, or the save fails to
//           read) ends that phase and opens the host's server again (WatchLoad).
//           The menu has a "Co-op" item, before Exit, that opens the co-op screen (CoopLobbyScreen) while the screen is
//           offered (CoopLobbyScreen.Offered: a co-op campaign, or the host's Avenger); CoopPauseHook adds it.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopPauseMenu extends UIScreenListener;

const QUIT_DELAY = 0.5;    // seconds: the network manager sends queued commands on its next tick

event OnInit(UIScreen Screen)
{
	if (UIPauseMenu(Screen) == none || UIShellStrategy(Screen) != none)
	{
		return;
	}
	if (class'CoopRules'.static.CoopMP() && XComHQPresentationLayer(Screen.Movie.Pres) != none)
	{
		Screen.PC.SetPause(true);
		`log("pause menu: paused (co-op campaign)",, 'CoopRules');
	}
	// the menu built its rows in its own OnInit, before the listeners hear of it
	if (class'CoopLobbyScreen'.static.Offered())
	{
		class'CoopPauseHook'.static.AddCoopItem(UIPauseMenu(Screen));
	}
	// a guest's new log lines go to the host while the menu is open (CoopGuestLogLink: a player leaves from here)
	class'CoopGuestLogLink'.static.PauseMenu(false);
}

event OnLoseFocus(UIScreen Screen)
{
	local UIPauseMenu Menu;
	local UILoadGame LoadScreen;
	local UIDialogueBox Box;
	local int Last;

	Menu = UIPauseMenu(Screen.Movie.Pres.ScreenStack.GetScreen(class'UIPauseMenu'));
	if (Menu == none || !(class'CoopRole'.static.CoopActive() || class'CoopLink'.static.JoinUnderWay()))
	{
		return;
	}
	Box = Screen.Movie.Pres.Get2DMovie().DialogBox;
	Last = Box.m_arrData.Length - 1;
	if (Last < 0)
	{
		return;
	}
	if (Box.m_arrData[Last].strTitle == Menu.m_kExitGameDialogue_title)
	{
		Box.m_arrData[Last].fnPreCloseCallback = OnExitAnswer;
	}
	else if (!class'CoopRole'.static.CoopActive())
	{
		return;    // a game outside co-op with a join under way: only its exit ends the join (OnExitAnswer)
	}
	else if (Box.m_arrData[Last].strTitle == Menu.m_kQuitGameDialogue_title)
	{
		Box.m_arrData[Last].fnCallback = OnQuitAnswer;
	}
	else if (Box.m_arrData[Last].strTitle == Menu.m_sRestartConfirm_title || Box.m_arrData[Last].strTitle == Menu.m_sRestartLadderConfirm_title)
	{
		Box.m_arrData[Last].fnCallback = OnRestartAnswer;
	}
	else
	{
		LoadScreen = UILoadGame(Screen.Movie.Pres.ScreenStack.GetScreen(class'UILoadGame'));
		if (LoadScreen != none && Box.m_arrData[Last].strTitle == LoadScreen.m_strLostProgressTitle)
		{
			Box.m_arrData[Last].fnCallback = OnLoadAnswer;
		}
	}
}

// The player accepted Exit to Main Menu. A join this game started away from the main menu (a Steam invite accepted in a
// campaign, CoopSteamJoin) has no join screen and so no Cancel. After the exit, its retry took the main menu into the
// host's campaign once the host answered (the test bot's exit in run 20261208-205905-test_recenthosts-guzrntwd: "the
// host did not answer yet; trying again" at 45.16, 3 s after the main menu came up). The exit ends that join.
function OnExitAnswer(name Action)
{
	if (Action != 'eUIAction_Accept')
	{
		return;
	}
	if (class'CoopRole'.static.CoopActive())
	{
		class'CoopLeaving'.static.Announce(class'CoopLeaving'.const.KIND_MENU);
		class'CoopGuestLogLink'.static.PauseMenu(true);
	}
	if (class'CoopLink'.static.JoinUnderWay())
	{
		class'CoopLink'.static.GuestStop("the player left" @ class'WorldInfo'.static.GetWorldInfo().GetMapName()
			@ "for the main menu before" @ class'CoopLink'.static.JoinTarget() @ "answered the join");
	}
}

function OnQuitAnswer(name Action)
{
	local UIPauseMenu Menu;

	if (Action != 'eUIAction_Accept')
	{
		return;
	}
	Menu = UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu'));
	if (!class'CoopLeaving'.static.Announce(class'CoopLeaving'.const.KIND_QUIT))
	{
		Menu.QuitGameDialogueCallback(Action);
		return;
	}
	class'CoopGuestLogLink'.static.PauseMenu(true);
	Menu.Hide();
	Menu.SetTimer(QUIT_DELAY, false, nameof(QuitNow), self);
}

function QuitNow()
{
	UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')).QuitGameDialogueCallback('eUIAction_Accept');
}

// Restart Mission rebuilds the mission: a watching machine leaves the replay, and the host closes the server, as for a
// launch (CoopLink.HostCloseForRestart). The menu's own callback restores the narrative counters and restarts the level.
function OnRestartAnswer(name Action)
{
	local CoopTacticalRuleset Rules;

	if (Action == 'eUIAction_Accept')
	{
		Rules = CoopTacticalRuleset(`TACTICALRULES);
		if (Rules != none)
		{
			Rules.LeaveReplayForRestart();
		}
		class'CoopLink'.static.HostCloseForRestart();
	}
	UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')).RestartMissionDialgoueCallback(Action);
}

function OnLoadAnswer(name Action)
{
	local UILoadGame LoadScreen;
	local bool bTold;

	LoadScreen = UILoadGame(`SCREENSTACK.GetScreen(class'UILoadGame'));
	if (Action != 'eUIAction_Accept')
	{
		LoadScreen.ProgressCheckCallback(Action);
		return;
	}
	bTold = class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_LOADING);
	if (class'CoopLink'.static.HostClosesForLoad())
	{
		bTold = class'CoopLeaving'.static.Announce(class'CoopLeaving'.const.KIND_LOAD) || bTold;
	}
	if (bTold)
	{
		LoadScreen.SetTimer(QUIT_DELAY, false, nameof(LoadNow), self);
		return;
	}
	LoadNow();
}

// The word has left: the host's server closes (CoopLink.HostCloseForLoad), and the load starts.
function LoadNow()
{
	local UILoadGame LoadScreen;

	LoadScreen = UILoadGame(`SCREENSTACK.GetScreen(class'UILoadGame'));
	class'CoopLink'.static.HostCloseForLoad();
	LoadScreen.ProgressCheckCallback('eUIAction_Accept');
	LoadScreen.SetTimer(1.0, false, nameof(WatchLoad), self);
}

// The load announced to the partners has not started, or did not finish: the player cancelled the version or DLC
// question, refused an out-of-date save, or the save failed to read. The phase ends, the host's server opens again
// (CoopLink.HostReopenAfterFailedLoad), and the next pick asks again. While the load runs (m_bLoadInProgress) or the
// screen asks about the save, the watch goes on. A load that succeeds pops this screen.
function WatchLoad()
{
	local UILoadGame LoadScreen;

	LoadScreen = UILoadGame(`SCREENSTACK.GetScreen(class'UILoadGame'));
	if (LoadScreen == none || class'CoopHeartbeat'.default.MyPhase != class'CoopHeartbeat'.const.PHASE_LOADING)
	{
		return;
	}
	if (LoadScreen.m_bLoadInProgress
		|| (LoadScreen.m_bPlayerHasConfirmedLosingProgress && LoadScreen.Movie.Pres.Get2DMovie().DialogBox.m_arrData.Length > 0))
	{
		LoadScreen.SetTimer(1.0, false, nameof(WatchLoad), self);
		return;
	}
	`log("pause menu: the load did not start: telling the partners",, 'CoopRules');
	LoadScreen.m_bPlayerHasConfirmedLosingProgress = false;
	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_LOADING);
	class'CoopLink'.static.HostReopenAfterFailedLoad();
}

defaultproperties
{
	ScreenClass = none;
}
