//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopPauseMenu.uc
//  PURPOSE: The pause menu pauses only when not IsMultiplayerGame() (UIPauseMenu.InitScreen);
//           in a co-op campaign it pauses as in single player (CoopRules). Closing it unpauses
//           in the base code either way. A paused copy keeps receiving network data.
//           Exit to Main Menu and Quit to Desktop tell the other players first (CoopLeaving): the menu's question
//           (UIDialogueBox.AddDialog) is in the dialog box's data when its push takes the focus from the menu, and
//           the listener hooks the player's answer there. The exit closes the connection 0.15 s after the answer
//           (UIPauseMenu.ExitGameDialogueCallback), time for the word to leave; the quit ends the game in the same
//           call, so the listener holds it for QUIT_DELAY.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopPauseMenu extends UIScreenListener;

const QUIT_DELAY = 0.5;    // seconds: the network manager sends queued commands on its next tick

event OnInit(UIScreen Screen)
{
	if (UIShellStrategy(Screen) == none && class'CoopRules'.static.CoopMP())
	{
		Screen.PC.SetPause(true);
		`log("pause menu: paused (co-op campaign)",, 'CoopRules');
	}
}

event OnLoseFocus(UIScreen Screen)
{
	local UIDialogueBox Box;
	local int Last;

	if (!class'CoopRole'.static.CoopActive())
	{
		return;
	}
	Box = Screen.Movie.Pres.Get2DMovie().DialogBox;
	Last = Box.m_arrData.Length - 1;
	if (Last < 0)
	{
		return;
	}
	if (Box.m_arrData[Last].strTitle == UIPauseMenu(Screen).m_kExitGameDialogue_title)
	{
		Box.m_arrData[Last].fnPreCloseCallback = OnExitAnswer;
	}
	else if (Box.m_arrData[Last].strTitle == UIPauseMenu(Screen).m_kQuitGameDialogue_title)
	{
		Box.m_arrData[Last].fnCallback = OnQuitAnswer;
	}
}

function OnExitAnswer(name Action)
{
	if (Action == 'eUIAction_Accept')
	{
		class'CoopLeaving'.static.Announce(class'CoopLeaving'.const.KIND_MENU);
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
	Menu.Hide();
	Menu.SetTimer(QUIT_DELAY, false, nameof(QuitNow), self);
}

function QuitNow()
{
	UIPauseMenu(`SCREENSTACK.GetScreen(class'UIPauseMenu')).QuitGameDialogueCallback('eUIAction_Accept');
}

defaultproperties
{
	ScreenClass = class'UIPauseMenu';
}
