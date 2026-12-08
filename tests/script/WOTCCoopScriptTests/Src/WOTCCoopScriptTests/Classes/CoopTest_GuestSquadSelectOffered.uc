// A guest's own Squad Select is the game's: the host says what its Squad Select is (CoopSquadView.KindOf), and a guest
// reads a screen of a mod's, or the game's with its slot list hidden, as replaced.
// Break: KindOf takes a subclass of UISquadSelect or a hidden slot list for the game's own.
class CoopTest_GuestSquadSelectOffered extends CoopScriptTest;

function Run()
{
	ExpectStr("the game's own screen", class'CoopSquadView'.static.KindOf(class'UISquadSelect', true), "");
	ExpectStr("a screen of a mod", class'CoopSquadView'.static.KindOf(class'CoopGuestSquadSelect', true), "CoopGuestSquadSelect");
	ExpectStr("a hidden list", class'CoopSquadView'.static.KindOf(class'UISquadSelect', false), "list hidden");
	Expect(!class'CoopSquadView'.static.Replaced(), "a guest that heard nothing reads the host's screen as replaced");
}
