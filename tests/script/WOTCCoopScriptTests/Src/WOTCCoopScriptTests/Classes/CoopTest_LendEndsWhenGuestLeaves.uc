// The host lent control to player 1 for a soldier, and the grant is still held back (a save or a held batch), so the host
// holds control. Player 1 leaves: the roll call finds it gone, and the lend ends, so the dialog over Squad Select does not
// stay up with nobody to close it.
// Break: GuestsGone leaves the lend of a gone guest open when the host holds control.
class CoopTest_LendEndsWhenGuestLeaves extends CoopScriptTest;

function Run()
{
	TestNet();
	BatonPlayers(0, Ints(1));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopSession'.default.bGrantAfterFlush = true;
	class'CoopSession'.default.GrantAfterFlushTo = 1;
	class'CoopSquadLend'.default.bLent = true;
	class'CoopSquadLend'.default.LendTo = 1;

	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSession'.static.GuestsGone(Ints(1));
	Expect(!class'CoopSquadLend'.default.bLent, "the lend of the guest that left is still open");
	Expect(!class'CoopSession'.default.bGrantAfterFlush, "the grant to the guest that left still waits");
	Expect(class'CoopSession'.default.bHasBaton, "the host lost control");
	class'CoopSquadLend'.default.bLent = false;
}
