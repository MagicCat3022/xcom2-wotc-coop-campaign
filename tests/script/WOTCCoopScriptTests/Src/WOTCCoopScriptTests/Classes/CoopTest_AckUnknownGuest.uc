// A relay that waits for a guest whose slot is not known yet (-1, CoopTacticalNet.ExpectedAckSlots) takes the ack of
// any one player (CoopTacticalNet.TakeAck).
// Break: TakeAck looks only for the acking player's own slot.
class CoopTest_AckUnknownGuest extends CoopScriptTest;

function Run()
{
	local array<int> Pending;

	Pending = Ints(-1);
	Expect(class'CoopTacticalNet'.static.TakeAck(Pending, 3), "the ack of player 3 did not complete a relay that waits for any one guest");
}
