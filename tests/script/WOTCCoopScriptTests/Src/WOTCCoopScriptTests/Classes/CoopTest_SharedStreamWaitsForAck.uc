// The host streams the frames of its own action to the guests one send at a time: the next send waits until every guest
// acknowledged the last one.
// Break: CoopSharedTurn.HostStreamDue drops the check that no acknowledgement is missing.
class CoopTest_SharedStreamWaitsForAck extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1));
	class'CoopDropWait'.static.NoteMissionAck(1);
	class'CoopSharedTurn'.default.Holder = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	class'CoopSharedTurn'.default.Phase = class'CoopSharedTurn'.const.PHASE_HELD;
	class'CoopSharedTurn'.default.bActed = true;
	class'CoopSharedTurn'.default.SyncedFrames = 4;
	class'CoopSharedTurn'.default.SentFrames = 10;
	class'CoopSharedTurn'.default.SyncAckSlots = Ints(1);
	Expect(!class'CoopSharedTurn'.static.HostStreamDue(12, false), "the host streamed while guest 1 had not acknowledged the last send");
	class'CoopSharedTurn'.static.TakeSyncAck(1);
	Expect(class'CoopSharedTurn'.static.HostStreamDue(12, false), "the host did not stream frames past its last send after every guest acknowledged it");
}
