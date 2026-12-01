// With 3-4 players a guest's request reaches only the host: when another guest holds control, the host passes the
// request on, naming that guest.
// Break: the host answers "CoopBatonNotMine" to a request while another guest holds control.
class CoopTest_RequestPassedToHolder extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 1;

	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0)));
	ExpectInts("the request passed on (asker, forced, holder)", Net.LastInts("CoopBatonRequest"), Ints(2, 0, 1));
	ExpectInt("answers to player 2", Net.Count("CoopBatonNotMine"), 0);
}
