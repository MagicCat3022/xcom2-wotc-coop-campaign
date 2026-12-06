// A refusal that answers the player's click goes before the toasts that wait (the notices are off here: the test has no
// HUD), once, and the toasts behind it keep their order. A second click moves nothing.
// Break: CoopToastPanel.ShowNow adds the refusal at the queue's end (CoopRoster.Toast), adds it twice, or reorders the
// toasts behind it; CoopSharedTurn.NotYourSoldier queues the refusal itself.
class CoopTest_RefusalToastFirst extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.static.Toast("Bob joined");
	class'CoopRoster'.static.Toast("Bob: on my way");
	class'CoopSharedTurn'.static.NotYourSoldier(0);
	class'CoopSharedTurn'.static.NotYourSoldier(0);
	ExpectStr("the toasts after two clicks", Toasts(), "Ann moves this soldier | Bob joined | Bob: on my way");
	class'CoopTacticalController'.static.NotYourSoldier(1);
	ExpectStr("the toasts after a click on Bob's soldier", Toasts(),
		"Bob moves this soldier on their turn | Ann moves this soldier | Bob joined | Bob: on my way");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
