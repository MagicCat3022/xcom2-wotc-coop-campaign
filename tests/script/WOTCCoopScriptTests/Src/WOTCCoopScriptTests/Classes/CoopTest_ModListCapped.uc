// A list of the refused join's dialog shows 10 mods whole; with 11 it shows the first 10 and "and 1 more".
// Break: CoopJoin.ListText cuts at another count, or drops the "and N more" line.
class CoopTest_ModListCapped extends CoopScriptTest;

function Run()
{
	local string Ten, Listed;
	local int i;

	for (i = 1; i <= 10; i++)
	{
		Ten $= " -Mod" $ i;
		Listed $= "\nMod" $ i;
	}
	ExpectStr("10 mods", class'CoopJoin'.static.DiffLists(Ten), "The host has, you lack:" $ Listed);
	ExpectStr("11 mods", class'CoopJoin'.static.DiffLists(Ten $ " -Mod11"),
		"The host has, you lack:" $ Listed $ "\nand 1 more");
}
