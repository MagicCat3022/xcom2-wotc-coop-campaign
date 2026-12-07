// The host streams the aliens' frames one send at a time, as it streams its own action: the next send waits until every
// guest acknowledged the last one.
// Break: CoopSharedTurn.AlienStreamDue drops the check that no acknowledgement is missing.
class CoopTest_SharedAlienStreamWaitsForAck extends CoopScriptTest;

function Run()
{
	AlienTurnHost(Ints(1), Ints(1));
	class'CoopSharedTurn'.default.SyncAckSlots = Ints(1);
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed the aliens' frames while guest 1 had not acknowledged the last send");
	class'CoopSharedTurn'.static.TakeSyncAck(1);
	Expect(class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host did not stream frames past its last send after every guest acknowledged it");
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(10, false), "the host sent again with no frame past its last send");
}
