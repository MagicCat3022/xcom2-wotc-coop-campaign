// A player that cannot start a story movie now tells the host why (CoopSharedMovie.ReadyText). A trip between maps
// comes first: a movie that starts during a map change dies with it, and a late start cannot join a movie mid-way
// (spike run 20261207-195656-test_seams_moviestart-jcshz_tj). "" when it can start.
// Break: ReadyText answers "" during a trip, or "" while the screens are not up.
class CoopTest_SharedMovieReadyText extends CoopScriptTest;

function Run()
{
	ExpectStr("on a trip with every screen up", class'CoopSharedMovie'.static.ReadyText(true, false, false, true, false, false),
		"on its way between maps");
	ExpectStr("its screens not up", class'CoopSharedMovie'.static.ReadyText(false, false, false, false, false, false),
		"its screens are not up");
	ExpectStr("another story movie under way", class'CoopSharedMovie'.static.ReadyText(false, false, false, true, true, true),
		"another story movie is under way");
	ExpectStr("ready", class'CoopSharedMovie'.static.ReadyText(false, false, false, true, false, false), "");
}
