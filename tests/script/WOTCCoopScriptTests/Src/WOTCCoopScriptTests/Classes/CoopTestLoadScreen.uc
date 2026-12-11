// The Load screen in a script test (CoopTest_LoadReadsAnsweredSave), without its Flash: a selection moves no
// highlight, and the accepted load keeps the file of the selected row in LoadedFile instead of loading it
// (UILoadGame.ProgressCheckCallback reads the selection).
class CoopTestLoadScreen extends UILoadGame;

var string LoadedFile;

simulated function SetSelection(int currentSelection)
{
	m_iCurrentSelection = currentSelection;
}

simulated public function ProgressCheckCallback(Name eAction)
{
	if (eAction == 'eUIAction_Accept')
	{
		LoadedFile = m_arrSaveGames[m_iCurrentSelection].Filename;
	}
}
