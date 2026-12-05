//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopNewCampaign.uc
//  PURPOSE: The "Co-op campaign" box on the game's new campaign screen (UIShellDifficulty, also a subclass of it).
//           A listener, not a class override: a mod that replaces the screen keeps working, and the box skips a
//           screen that lacks the widgets it needs, with a log line (a mod that removed them, or the pause menu's
//           Change Difficulty, where a campaign is already running). The main menu clears the choice
//           (CoopNewCampaign.Reset), as the new campaign screen does when it opens.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopNewCampaign extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UIShellDifficulty Difficulty;

	if (UIShell(Screen) != none)
	{
		class'CoopNewCampaign'.static.Reset();
		return;
	}
	Difficulty = UIShellDifficulty(Screen);
	if (Difficulty == none)
	{
		return;
	}
	class'CoopNewCampaign'.static.Reset();
	if (Difficulty.m_bIsPlayingGame)
	{
		return;
	}
	if (Difficulty.m_BottomPanel == none || Difficulty.m_FirstTimeVOMechaItem == none || Difficulty.m_SubtitlesMechaItem == none
		|| Difficulty.m_StartButton == none)
	{
		`log("new campaign: no co-op box, the screen lacks its option rows or its Start button",, 'CoopNewCampaign');
		return;
	}
	Difficulty.Spawn(class'CoopNewCampaignRow', Difficulty.m_BottomPanel).InitRow();
}

defaultproperties
{
	ScreenClass = none;
}
