// The turn banner names the player whose turn it is, in capitals; this machine's own turn is YOUR TURN.
// Break: CoopTurnBanner.TurnText names another player by the slot's number ("PLAYER 2'S TURN").
class CoopTest_TurnBannerName extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRole'.default.LocalSlotOverride = 0;
	ExpectStr("the guest's turn on the host", class'CoopTurnBanner'.static.TurnText(1), "BOB'S TURN");
	ExpectStr("the host's own turn", class'CoopTurnBanner'.static.TurnText(0), "YOUR TURN");
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
