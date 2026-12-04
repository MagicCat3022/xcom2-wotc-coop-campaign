// The tag on a unit flag shows the player's name in capitals, at most 8 letters, not "HOST" or "P2" (the retag check also
// sees a renamed player).
// Break: TagLabel returns OwnerLabel, or does not cut a long name (it would cover the flag's rank icon).
class CoopTest_FlagTagName extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Ilyushinski");
	ExpectStr("the host", class'CoopUnitFlag'.static.TagLabel(0), "ANN");
	ExpectStr("a long name", class'CoopUnitFlag'.static.TagLabel(1), "ILYUSHIN");
	class'CoopRoster'.default.PlayerNames.Length = 0;
	ExpectStr("a player without a name", class'CoopUnitFlag'.static.TagLabel(1), Caps(class'CoopRoster'.static.ShortName(1)));
}
