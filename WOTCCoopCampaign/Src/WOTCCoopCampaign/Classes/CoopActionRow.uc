//---------------------------------------------------------------------------------------
//  FILE:    CoopActionRow.uc
//  PURPOSE: One action of a co-op list: the co-op panel's ("CHAT", "ASK FOR CONTROL", "FOLLOW ANN", "HOST ADDRESS";
//           CoopPlayersPanel) and the co-op screen's ("HOST CO-OP", "INVITE A STEAM FRIEND"; CoopLobbyScreen). The
//           game's own list item (UIMechaListItem, as CoopListRow, so a screenshot's log can say what it reads) with its
//           text only, no button. A click, the Enter key and the pad's A button run the action (OnAction, which the list's
//           owner sets); a disabled row does nothing.
//---------------------------------------------------------------------------------------
class CoopActionRow extends CoopListRow;

var name Action;

delegate OnAction(name RowAction);

simulated function Click()
{
	if (OnAction != none && !bDisabled && bIsVisible)
	{
		Movie.Pres.PlayUISound(eSUISound_MenuSelect);
		OnAction(Action);
	}
}
