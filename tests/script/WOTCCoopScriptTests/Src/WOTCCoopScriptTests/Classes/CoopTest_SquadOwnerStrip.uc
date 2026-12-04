// A slot's owner reads as the player's name in capitals and in the player's colour, with no role word: "< ANN >" with
// the arrows of a choice at the host, "ANN" at a guest. Two players of one name read alike and differ by colour. The
// name is escaped for Flash HTML.
// Break: CoopSlotOwner.NameHtml or Plain shows the slot's tag ("HOST", "P2") or the Steam name, leaves the name in
// lower case or unescaped, shows a guest the arrows, or colours the name by another slot.
class CoopTest_SquadOwnerStrip extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("<3 Kim & Co");
	ExpectStr("the host's soldier, a choice", class'CoopSlotOwner'.static.Plain(0, true), "&lt; ANN &gt;");
	ExpectStr("a guest sees the name", class'CoopSlotOwner'.static.Plain(0, false), "ANN");
	ExpectStr("player 2, escaped", class'CoopSlotOwner'.static.Plain(1, true), "&lt; &lt;3 KIM &amp; CO &gt;");
	ExpectText("the host's colour", class'CoopSlotOwner'.static.NameHtml(0, false, 0), "<font color='#FDCE2B'>ANN</font>");
	ExpectText("player 2's colour", class'CoopSlotOwner'.static.NameHtml(1, false, 0), "<font color='#53B45E'>&lt;3 KIM &amp; CO</font>");
	Expect(InStr(class'CoopSlotOwner'.static.NameHtml(0, false, 0), "&lt;") == INDEX_NONE, "a guest's text has no arrow");
	ExpectText("the arrow under the mouse", class'CoopSlotOwner'.static.NameHtml(0, true, 1), "<font color='#9ACBCB'>&lt;</font>");
	ExpectText("the hovered arrow", class'CoopSlotOwner'.static.NameHtml(0, true, 1), "<font color='#FFFFFF'>&gt;</font>");
	ExpectStr("a preview asks to give", class'CoopSlotOwner'.static.Plain(1, true, "GIVE"), "&lt; &lt;3 KIM &amp; CO GIVE &gt;");
	ExpectText("the word in warning yellow", class'CoopSlotOwner'.static.NameHtml(0, true, 0, "GIVE"), "<font color='#FDCE2B'>GIVE</font>");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
