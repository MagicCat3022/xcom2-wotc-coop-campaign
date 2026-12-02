// With 3-4 players the host's commands reach every guest, so a grant does too: only the guest it names acts on it.
// Break: CoopSession acts on a "CoopBatonGrant" that names another player.
class CoopTest_GrantForOtherIgnored extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(2);
	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(1, 1, 0));
	Expect(!class'CoopSession'.default.bHasBaton && !class'CoopSession'.default.bGrantPending,
		"player 2 took the grant to player 1");
	ExpectInt("commands player 2 sent", Net.Sent.Length, 0);

	BatonPlayers(1);
	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(1, 1, 0));
	Expect(class'CoopSession'.default.bHasBaton, "player 1 did not take its grant");
}
