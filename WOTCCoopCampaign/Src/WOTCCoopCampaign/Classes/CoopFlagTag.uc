//---------------------------------------------------------------------------------------
//  FILE:    CoopFlagTag.uc
//  PURPOSE: The owner tag on a unit flag (the owner's name, "ANN"; CoopUnitFlag.Retag). It remembers the slot and the
//           name it shows, so the once-a-second check (CoopUnitFlag.TagAll) changes only the tags whose owner or
//           name changed.
//---------------------------------------------------------------------------------------
class CoopFlagTag extends UIText;

var int ShownOwner;   // the slot the tag shows; CoopOwnership.NO_OWNER while it is hidden
var string ShownName; // the text the tag shows

defaultproperties
{
	ShownOwner = -1
}
