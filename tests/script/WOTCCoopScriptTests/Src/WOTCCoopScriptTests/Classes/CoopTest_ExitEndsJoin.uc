// A game away from the main menu started a join that the host has not answered: a Steam invite accepted in a
// single-player campaign (CoopSteamJoin) shows no join screen, so the player has no Cancel. The player accepts Exit to
// Main Menu: the join ends, and no later tick tries the host again. Without that, the join's retry took the main menu
// into the host's campaign once the host answered (the test bot's exit in run
// 20261208-205905-test_recenthosts-guzrntwd, B at 45.16 and 46.19).
// Break: UIScreenListener_CoopPauseMenu.OnExitAnswer leaves the join running.
class CoopTest_ExitEndsJoin extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local UIScreenListener_CoopPauseMenu Listener;
	local int i;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 1000;
	class'CoopRole'.default.bIgnoreRollCalls = false;
	class'CoopLink'.default.GuestHost = "";
	class'CoopLink'.default.bGuestSteam = false;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.bForcePending = false;
	class'CoopLink'.default.AttemptAt = 0;
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopLink'.static.GuestConnect("127.0.0.1", 7878);
	Net.bClientConnection = true;    // the join's attempt
	Expect(class'CoopLink'.static.JoinUnderWay(), "no join under way after the invite");
	ExpectInt("join screens", int(class'CoopMissionLoading'.default.bActive), 0);

	Listener = new class'UIScreenListener_CoopPauseMenu';
	Listener.OnExitAnswer('eUIAction_Accept');
	Net.Disconnect();    // the game's exit (UIPauseMenu.ExitGameDialogueCallback)
	Expect(!class'CoopLink'.static.JoinUnderWay(), "the join is under way after the player's exit");
	for (i = 0; i < 3; i++)
	{
		class'CoopMissionLoading'.default.TestClock += int(class'CoopLink'.default.ConnectAnswerSeconds);
		class'CoopLink'.static.Tick();
	}
	ExpectInt("connection attempts", Net.ClientsCreated, 1);

	class'CoopLink'.static.GuestStop("the test ends");
	class'CoopMissionLoading'.default.bTestClock = false;
}
