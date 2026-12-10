//---------------------------------------------------------------------------------------
//  FILE:    CoopPickRow.uc
//  PURPOSE: One choice of a co-op picker (CoopAssignScreen): the game's two-column list row (CoopListRow) that carries
//           what it picks, an id: a soldier's object ID, a player's slot. A click, the Enter key and the pad's A run
//           OnPick with the id; a disabled row does nothing.
//---------------------------------------------------------------------------------------
class CoopPickRow extends CoopListRow;

var int PickId;

delegate OnPick(int Id);

simulated function Click()
{
	if (OnPick != none && !bDisabled && bIsVisible)
	{
		Movie.Pres.PlayUISound(eSUISound_MenuSelect);
		OnPick(PickId);
	}
}
