// A partial history is a delta against the history every guest holds, so the aliens' frames go out only while every
// connected guest holds the mission and no whole history is on its way: a guest that connected and has not acknowledged the
// mission history holds them, and so does a mission history that still waits for acknowledgements.
// Break: CoopSharedTurn.AlienStreamDue drops MaySync().
class CoopTest_SharedAlienStreamWaitsForMission extends CoopScriptTest;

function Run()
{
	AlienTurnHost(Ints(1, 2), Ints(1));
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed while guest 2 had not acknowledged the mission");
	class'CoopDropWait'.static.NoteMissionAck(2);
	Expect(class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host did not stream after every guest held the mission");
	class'CoopTacticalNet'.default.MissionAckSlots = Ints(2);
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed while the mission history waited for guest 2's acknowledgement");
	class'CoopTacticalNet'.default.MissionAckSlots.Length = 0;
}
