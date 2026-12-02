// A guest woke from a freeze, its host had closed its connection, and its kismet state reaches the host: the host does not
// take it. The state of a live guest is taken.
// Control: the state of player 2, which is live.
// Break: CoopTacticalNet.ReceiveKismet takes the state of a guest without asking whether it is live.
class CoopTest_KismetFromClosedGuestIgnored extends CoopScriptTest;

function Run()
{
	local array<int> Values;
	local int i;

	TestNet();
	BatonPlayers(0, Ints(2));
	class'CoopTacticalKismet'.default.IncomingTotal = 0;
	class'CoopTacticalKismet'.default.Incoming.Length = 0;
	// one chunk of a state of 3000 ints: sender, total, offset, 200 ints
	Values.AddItem(1);
	Values.AddItem(3000);
	Values.AddItem(0);
	for (i = 0; i < class'CoopTacticalKismet'.const.CHUNK; i++)
	{
		Values.AddItem(5);
	}
	class'CoopTacticalNet'.static.ReceiveKismet(IntParams(Values));
	ExpectInt("ints of the state of a guest that is not live", class'CoopTacticalKismet'.default.Incoming.Length, 0);

	Values[0] = 2;
	class'CoopTacticalNet'.static.ReceiveKismet(IntParams(Values));
	ExpectInt("ints of the state of a live guest", class'CoopTacticalKismet'.default.Incoming.Length, class'CoopTacticalKismet'.const.CHUNK);
	class'CoopTacticalKismet'.default.IncomingTotal = 0;
	class'CoopTacticalKismet'.default.Incoming.Length = 0;
}
