// A request the host passes on reaches every guest: a guest without control answers only when the request names it
// as the holder, so the asker waits for the holder's answer.
// Break: every guest without control answers "CoopBatonNotMine": the asker gives up while the holder's prompt is up.
class CoopTest_BystanderSilent extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(3);
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0, 1)));
	ExpectInt("commands player 3 sent", Net.Sent.Length, 0);

	BatonPlayers(1);
	Session.OnRemoteCommand("CoopBatonRequest", IntParams(Ints(2, 0, 1)));
	ExpectInts("player 1's answer (receiver, answerer)", Net.LastInts("CoopBatonNotMine"), Ints(2, 1));
}
