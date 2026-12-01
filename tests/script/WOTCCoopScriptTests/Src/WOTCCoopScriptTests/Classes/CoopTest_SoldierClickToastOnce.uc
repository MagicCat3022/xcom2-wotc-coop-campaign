// Two clicks on another player's soldier queue one toast that names the player who moves it.
// Break: CoopTacticalController.NotYourSoldier queues the toast again while it waits, or names the slot, not the
// player.
class CoopTest_SoldierClickToastOnce extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopTacticalController'.static.NotYourSoldier(0);
	class'CoopTacticalController'.static.NotYourSoldier(0);
	ExpectStr("the toasts", Toasts(), "Ann moves this soldier on their turn");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
