// A guest's own Squad Select is the game's: the host says what its Squad Select is (CoopSquadView.KindOf), and a guest
// reads a screen of a mod's, or the game's with its slot list hidden, as replaced. The guest's pending mark follows the
// last edit it sent (CoopGuestSquadSelect.PendingSoldier): on while it waits, off when it landed, was refused, or has
// waited so long that the host's answer is not coming.
// Break: KindOf takes a subclass of UISquadSelect or a hidden slot list for the game's own, or PendingSoldier keeps the
// mark on after the edit landed or without an end.
class CoopTest_GuestSquadSelectOffered extends CoopScriptTest;

function Run()
{
	local int SavedState, SavedSoldier;
	local float At;

	ExpectStr("the game's own screen", class'CoopSquadView'.static.KindOf(class'UISquadSelect', true), "");
	ExpectStr("a screen of a mod", class'CoopSquadView'.static.KindOf(class'CoopGuestSquadSelect', true), "CoopGuestSquadSelect");
	ExpectStr("a hidden list", class'CoopSquadView'.static.KindOf(class'UISquadSelect', false), "list hidden");
	Expect(!class'CoopSquadView'.static.Replaced(), "a guest that heard nothing reads the host's screen as replaced");

	SavedState = class'CoopSquadEdit'.default.SentState;
	SavedSoldier = class'CoopSquadEdit'.default.Sent.Soldier;
	At = class'CoopSquadEdit'.default.SentAt;
	class'CoopSquadEdit'.default.Sent.Soldier = 4242;
	class'CoopSquadEdit'.default.SentAt = class'CoopSession'.static.Now();
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_WAITING;
	ExpectInt("a change that waits", class'CoopGuestSquadSelect'.static.PendingSoldier(), 4242);
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_LANDED;
	ExpectInt("a change that landed", class'CoopGuestSquadSelect'.static.PendingSoldier(), 0);
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_REFUSED;
	ExpectInt("a change that was refused", class'CoopGuestSquadSelect'.static.PendingSoldier(), 0);
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_WAITING;
	class'CoopSquadEdit'.default.SentAt = class'CoopSession'.static.Now() - 1000;
	ExpectInt("a change nobody answered", class'CoopGuestSquadSelect'.static.PendingSoldier(), 0);

	class'CoopSquadEdit'.default.SentState = SavedState;
	class'CoopSquadEdit'.default.Sent.Soldier = SavedSoldier;
	class'CoopSquadEdit'.default.SentAt = At;
}
