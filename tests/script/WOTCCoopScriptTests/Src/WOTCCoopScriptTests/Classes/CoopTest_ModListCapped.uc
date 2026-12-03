// A list of the refused join's screen shows 10 mods whole; with 11 it shows the first 10 and "and 1 more".
// Break: CoopJoin.Listed cuts at another count, or drops the "and N more" row.
class CoopTest_ModListCapped extends CoopScriptTest;

function Run()
{
	local array<string> Names, Rows;
	local int i;

	for (i = 1; i <= 10; i++)
	{
		Names.AddItem("Mod" $ i);
	}
	Rows = class'CoopJoin'.static.Listed(Names);
	ExpectInt("10 mods", Rows.Length, 10);
	ExpectStr("10 mods, the last", Rows[9], "Mod10");
	Names.AddItem("Mod11");
	Rows = class'CoopJoin'.static.Listed(Names);
	ExpectInt("11 mods", Rows.Length, 11);
	ExpectStr("11 mods, the cut", Rows[10], "and 1 more");
	ExpectStr("11 mods, the last name", Rows[9], "Mod10");
}
