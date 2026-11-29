// The host's relay waits for one ack per guest (CoopTacticalNet.TakeAck): only the last missing ack completes it.
// Break: TakeAck reports completion on any ack, or never.
class CoopTest_AckLastCompletes extends CoopScriptTest;

function Run()
{
	local array<int> Pending;

	Pending = Ints(1, 2);
	Expect(!class'CoopTacticalNet'.static.TakeAck(Pending, 2), "the ack of player 2 completed the relay while player 1's was missing");
	Expect(class'CoopTacticalNet'.static.TakeAck(Pending, 1), "the last missing ack (player 1) did not complete the relay");
	ExpectInt("acks still missing", Pending.Length, 0);
}
