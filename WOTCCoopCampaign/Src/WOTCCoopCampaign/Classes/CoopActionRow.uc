//---------------------------------------------------------------------------------------
//  FILE:    CoopActionRow.uc
//  PURPOSE: One action of the co-op panel ("CHAT", "ASK FOR CONTROL", "FOLLOW ANN", "HOST ADDRESS"): the game's own list
//           item (UIMechaListItem) with its text only, no button. A click, the Enter key and the pad's A button run the
//           action (CoopPlayersPanel.RunAction); a disabled row does nothing.
//---------------------------------------------------------------------------------------
class CoopActionRow extends UIMechaListItem;

var CoopPlayersPanel Handler;
var name Action;

simulated function Click()
{
	if (Handler != none && !bDisabled && bIsVisible)
	{
		Movie.Pres.PlayUISound(eSUISound_MenuSelect);
		Handler.RunAction(Action);
	}
}
