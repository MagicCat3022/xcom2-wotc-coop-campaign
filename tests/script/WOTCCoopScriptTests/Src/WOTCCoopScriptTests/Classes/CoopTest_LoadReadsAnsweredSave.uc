// The host loads a save from its pause menu's Load screen with a guest connected: the load waits QUIT_DELAY for the
// word to leave. During the wait the row under the cursor takes the selection (UISaveLoadGameListItem.OnMouseEvent),
// and the question's Confirm button sits over the list's fourth row: in the live game of 2026-12-10 ten such loads read
// the fourth row's older save. The load reads the save of the row the player answered the question for.
// Break: UIScreenListener_CoopPauseMenu.StartLoad accepts the selection the cursor left.
class CoopTest_LoadReadsAnsweredSave extends CoopScriptTest;

function Run()
{
	local CoopTestLoadScreen Screen;
	local UIScreenListener_CoopPauseMenu Listener;
	local OnlineSubsystem.OnlineSaveGame Save;
	local int i;

	class'CoopTest_HostLoadWaitsForGuests'.static.HostLoading(TestNet(), Ints(1));
	Screen = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopTestLoadScreen');
	for (i = 4; i > 0; i--)
	{
		Save.Filename = "save_Save" @ i;
		Screen.m_arrSaveGames.AddItem(Save);
	}
	Screen.m_iCurrentSelection = 0;
	Listener = new class'UIScreenListener_CoopPauseMenu';
	Listener.LoadAnswer(Screen, 'eUIAction_Accept');
	Screen.SetSelection(3);    // the row under the cursor during the wait
	Listener.StartLoad(Screen);    // the wait's end (LoadNow)
	ExpectStr("the save the load reads", Screen.LoadedFile, "save_Save 4");
	Screen.Destroy();
}
