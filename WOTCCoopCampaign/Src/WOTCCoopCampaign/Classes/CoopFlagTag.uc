//---------------------------------------------------------------------------------------
//  FILE:    CoopFlagTag.uc
//  PURPOSE: The owner tag on a unit flag ("HOST", "P2"; CoopUnitFlag.Retag). It remembers the slot it shows, so
//           the once-a-second check (CoopUnitFlag.TagAll) changes only the tags whose owner changed.
//---------------------------------------------------------------------------------------
class CoopFlagTag extends UIText;

var int ShownOwner;   // the slot the tag shows; CoopOwnership.NO_OWNER while it is hidden

defaultproperties
{
	ShownOwner = -1
}
