// A player's short name keeps a name of 24 characters whole and cuts a name of 25 to 21 characters and "...".
// Break: CoopRoster.ShortName cuts at another length, or drops the "...".
class CoopTest_ShortNameLimit extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Meowster's Kitten Extrao");
	class'CoopRoster'.default.PlayerNames.AddItem("Meowster's Kitten Extraor");
	ExpectStr("24 characters", class'CoopRoster'.static.ShortName(0), "Meowster's Kitten Extrao");
	ExpectStr("25 characters", class'CoopRoster'.static.ShortName(1), "Meowster's Kitten Ext...");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
