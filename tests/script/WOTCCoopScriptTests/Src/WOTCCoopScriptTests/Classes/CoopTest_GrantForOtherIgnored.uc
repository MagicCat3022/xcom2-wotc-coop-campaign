// With 3-4 players the host's commands reach every guest, so a grant does too: only the guest it names takes control.
// Break: CoopSession takes a "CoopBatonGrant" without checking the player it names.
class CoopTest_GrantForOtherIgnored extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(2);
	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(1, 1));
	Expect(!class'CoopSession'.default.bHasBaton && !class'CoopSession'.default.bGrantPending,
		"player 2 took the grant to player 1");

	BatonPlayers(1);
	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(1, 1));
	Expect(class'CoopSession'.default.bHasBaton, "player 1 did not take its grant");
}
