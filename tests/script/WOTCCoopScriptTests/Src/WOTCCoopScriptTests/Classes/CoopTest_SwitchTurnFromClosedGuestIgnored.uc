// A guest woke from a freeze, its host had closed its connection, and its hand-over to another guest reaches the host:
// the host does not forward the switch. The switch of a live guest waits for the relay's acks as usual.
// Control: the switch of player 2, which is live.
// Break: CoopTacticalNet.ReceiveSwitchTurn takes the switch of a guest without asking whether it is live.
class CoopTest_SwitchTurnFromClosedGuestIgnored extends CoopScriptTest;

function Run()
{
	TestNet();
	BatonPlayers(0, Ints(2));
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(2);    // the guests have not acknowledged the relay: the switch waits
	class'CoopTacticalNet'.default.PendingSwitchSlot = -1;

	class'CoopTacticalNet'.static.ReceiveSwitchTurn(IntParams(Ints(1, 2, 77, 3, 0)), none);
	ExpectInt("switch waiting for the relay, from a guest that is not live", class'CoopTacticalNet'.default.PendingSwitchSlot, -1);

	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopTacticalNet'.static.ReceiveSwitchTurn(IntParams(Ints(2, 1, 78, 3, 0)), none);
	ExpectInt("switch waiting for the relay, from a live guest", class'CoopTacticalNet'.default.PendingSwitchSlot, 1);
	ExpectInt("its initiative", class'CoopTacticalNet'.default.PendingSwitchInitiative, 78);
	class'CoopTacticalNet'.default.RelayAckSlots.Length = 0;
	class'CoopTacticalNet'.default.PendingSwitchSlot = -1;
}
