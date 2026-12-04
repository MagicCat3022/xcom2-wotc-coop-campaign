// Squad Select's Player button names the player and no role: "Player: Ann", not "Player: HOST Ann" (design rule: show
// the name). Two players of one name read alike on the button; the colored line under it tells them apart.
// Break: UIScreenListener_CoopSquadAssign.PlayerText goes back to the slot's tag before the name.
class CoopTest_SquadPlayerButtonNamesPlayer extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Sam");
	class'CoopRoster'.default.PlayerNames.AddItem("<3 Kim & Co");
	ExpectStr("the host", class'UIScreenListener_CoopSquadAssign'.static.PlayerText(0), "Player: Sam");
	ExpectStr("player 2, escaped", class'UIScreenListener_CoopSquadAssign'.static.PlayerText(1), "Player: &lt;3 Kim &amp; Co");
	ExpectStr("no owner", class'UIScreenListener_CoopSquadAssign'.static.PlayerText(class'CoopOwnership'.const.NO_OWNER), "Player: nobody");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
