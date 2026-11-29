// An ack from a player the relay does not wait for changes nothing (CoopTacticalNet.TakeAck; commit 7b396e5). TakeAck
// counted such an ack as the first missing one's ("Idx = 0"), so the relay went on before that guest had the frames.
// Break: TakeAck counts an ack from an unknown slot against Pending[0].
class CoopTest_AckStrayIgnored extends CoopScriptTest;

function Run()
{
	local array<int> Pending;

	Pending = Ints(2);
	Expect(!class'CoopTacticalNet'.static.TakeAck(Pending, 3), "an ack from player 3 completed a relay that waits for player 2");
	ExpectInts("the acks still missing", Pending, Ints(2));
}
