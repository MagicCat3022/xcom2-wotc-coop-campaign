// Two clicks on another player's soldier queue one toast that names the soldier's player and the player who moves it.
// Break: CoopTacticalController.NotYourSoldier queues the toast again while it waits, or names the slots, not the
// players.
class CoopTest_SoldierClickToastOnce extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopTacticalController'.static.NotYourSoldier(1, 0);
	class'CoopTacticalController'.static.NotYourSoldier(1, 0);
	ExpectStr("the toasts", Toasts(), "Bob's soldier: Ann moves it on their turn");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
