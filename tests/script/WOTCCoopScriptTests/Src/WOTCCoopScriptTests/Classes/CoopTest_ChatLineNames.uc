// A chat line shows the co-op roster's name for the sender's slot, in the player's colour, on every machine: not the
// Steam name the game's own chat sends, and a slot label while the name is not known yet.
// Break: CoopChat.LineHtml names the slot with its label ("Player 2") or the local player's name for every line.
class CoopTest_ChatLineNames extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	ExpectStr("the host's line", class'CoopChat'.static.LineHtml(0, "Moving up"), "<font color='#FDCE2B'>Ann: Moving up</font>");
	ExpectStr("a guest's line", class'CoopChat'.static.LineHtml(1, "Squad two"), "<font color='#53B45E'>Bob: Squad two</font>");
	ExpectStr("a third player with no name yet", class'CoopChat'.static.LineHtml(2, "Hi"), "<font color='#E07CE8'>Player 3: Hi</font>");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
