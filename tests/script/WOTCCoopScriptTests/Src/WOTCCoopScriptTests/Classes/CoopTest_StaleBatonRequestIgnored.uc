// A guest's request for control reaches the host with no connection: the host answers a request from a slot it no longer
// has connected with nothing. A request from a connected slot gets the grant.
// Break: CoopSession answers a "CoopBatonRequest" from a slot that is not live.
class CoopTest_StaleBatonRequestIgnored extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0);
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(1, 0)));
	ExpectInt("grants sent to a slot that is not connected", Net.Count("CoopBatonGrant"), 0);

	BatonPlayers(0, Ints(1));
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(1, 0)));
	ExpectInt("grants sent to a connected slot", Net.Count("CoopBatonGrant"), 1);
}
