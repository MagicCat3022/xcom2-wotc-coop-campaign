// A mission's start, or its restart, drops the turn banner the last attempt showed: the counter on the mission HUD waits
// for a banner of the new attempt.
// Break: CoopTurnBanner.ForgetShown leaves the shown turn.
class CoopTest_TurnBannerForgetShown extends CoopScriptTest;

function Run()
{
	class'CoopTurnBanner'.default.ShownSlot = 1;
	class'CoopTurnBanner'.default.ShownMap = "Plot_Test";
	class'CoopTurnBanner'.static.ForgetShown();
	ExpectInt("the shown turn after the mission began again", class'CoopTurnBanner'.default.ShownSlot, -1);
	ExpectStr("the shown map after the mission began again", class'CoopTurnBanner'.default.ShownMap, "");
}
