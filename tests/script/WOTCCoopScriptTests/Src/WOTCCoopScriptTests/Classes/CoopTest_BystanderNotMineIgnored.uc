// The host's request reaches every guest, and each guest without control answers "CoopBatonNotMine". With 3-4
// players the host takes control from such an answer only when it comes from the guest the host knows with control.
// Break: the host takes control on any "CoopBatonNotMine": it and the guest with control both hold it.
class CoopTest_BystanderNotMineIgnored extends CoopScriptTest;

function Run()
{
	local CoopSession Session;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 2;
	class'CoopSession'.default.bRequestSent = true;

	Session.OnRemoteCommand("CoopBatonNotMine", IntParams(Ints(0, 1)));
	Expect(!class'CoopSession'.default.bHasBaton, "the host took control on player 1's answer");
	Expect(class'CoopSession'.default.bRequestSent, "the host's request ended on player 1's answer");

	Session.OnRemoteCommand("CoopBatonNotMine", IntParams(Ints(0, 2)));
	Expect(class'CoopSession'.default.bHasBaton, "the host did not take control when player 2 does not hold it");
}
