// The Armory's owner row (CoopOwnerRow) shows "ANN" in capitals with no role tag, and Right and Left walk the owners the same
// way round: the host, each player, nobody, the host.
// Break: CoopOwnerRow.NextOwner or PrevOwner skips "nobody" or a player, or the value leaves the name unescaped, or in lower case.
class CoopTest_OwnerRowCycle extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("<3 Kim & Co");
	ExpectStr("the host's soldier", class'CoopOwnerRow'.static.OwnerValue(0), "ANN");
	ExpectStr("player 2's soldier", class'CoopOwnerRow'.static.OwnerValue(1), "&lt;3 KIM &amp; CO");
	ExpectStr("nobody's soldier", class'CoopOwnerRow'.static.OwnerValue(class'CoopOwnership'.const.NO_OWNER), "NOBODY");
	ExpectInt("Right from the host", class'CoopOwnerRow'.static.NextOwner(0, 3), 1);
	ExpectInt("Right from the last player", class'CoopOwnerRow'.static.NextOwner(2, 3), class'CoopOwnership'.const.NO_OWNER);
	ExpectInt("Right from nobody", class'CoopOwnerRow'.static.NextOwner(class'CoopOwnership'.const.NO_OWNER, 3), 0);
	ExpectInt("Left from the host", class'CoopOwnerRow'.static.PrevOwner(0, 3), class'CoopOwnership'.const.NO_OWNER);
	ExpectInt("Left from nobody", class'CoopOwnerRow'.static.PrevOwner(class'CoopOwnership'.const.NO_OWNER, 3), 2);
	ExpectInt("Left from player 2", class'CoopOwnerRow'.static.PrevOwner(2, 3), 1);
	ExpectInt("Left from nobody, one player", class'CoopOwnerRow'.static.PrevOwner(class'CoopOwnership'.const.NO_OWNER, 1), 0);
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
