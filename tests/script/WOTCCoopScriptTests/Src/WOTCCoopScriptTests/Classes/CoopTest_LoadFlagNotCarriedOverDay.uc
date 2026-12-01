// CoopTest_LoadFlagNotCarriedOver with an old load that began 13 h ago.
// Break: CoopRole.SlotConnected keeps the slot's loading flag, so the new game's load keeps the old start, which reads
// as -11 h, and the roll call ends while the new game loads.
class CoopTest_LoadFlagNotCarriedOverDay extends CoopTest_LoadFlagNotCarriedOver;

defaultproperties
{
	OldAge=46800
}
