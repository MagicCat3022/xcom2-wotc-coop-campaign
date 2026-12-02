// Player 1 holds control and gives it to player 2, who left after player 1 promised it control: the host takes control
// instead of passing the grant on, and tells the guests ("CoopBatonTaken").
// Break: the host passes the grant on to player 2: nobody holds control until the host takes it.
class CoopTest_GrantToLeftPlayer extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1));
	class'CoopSession'.default.HolderSlot = 1;

	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(2, 2, 1));
	Expect(class'CoopSession'.default.bHasBaton, "the host does not hold control");
	ExpectInt("grants passed on", Net.Count("CoopBatonGrant"), 0);
	ExpectInt("\"CoopBatonTaken\" sent", Net.Count("CoopBatonTaken"), 1);
}
