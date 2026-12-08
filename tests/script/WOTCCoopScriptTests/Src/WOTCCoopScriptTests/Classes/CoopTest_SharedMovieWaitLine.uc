// A player whose movie ended while others still watch reads who they are, in the game's words
// (CoopSharedMovie.WaitText): never the player itself, and nothing once nobody else watches.
// Break: WaitText names the player itself, or joins two names without "and".
class CoopTest_SharedMovieWaitLine extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.PlayerNames.AddItem("Cleo");
	ExpectStr("the host still watches", class'CoopSharedMovie'.static.WaitText(Ints(0, 1), 1), "Ann is still watching the cutscene.");
	ExpectStr("two others still watch", class'CoopSharedMovie'.static.WaitText(Ints(0, 2, 1), 1),
		"Ann and Cleo are still watching the cutscene.");
	ExpectStr("nobody else watches", class'CoopSharedMovie'.static.WaitText(Ints(1), 1), "");
}
