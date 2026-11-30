// A guest outside the mission (it rejoined, has the mission history and waits to load the map) acknowledges a relay with
// "CoopMissionHistoryAck", as every whole history. That ack completes the relay that waits for it, and the switch the
// host holds for that relay goes on.
// Break: the host takes that ack only for the mission history (MissionAckSlots), so the switch waits for good.
class CoopTest_RelayAckOutsideMission extends CoopScriptTest;

function Run()
{
	local CoopTacticalNet Net;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(2);
	class'CoopTacticalNet'.default.PendingSwitchSlot = 2;

	Net = new class'CoopTacticalNet';
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));
	ExpectInt("acks the relay still waits for", class'CoopTacticalNet'.default.RelayAckSlots.Length, 0);
	ExpectInt("the player whose switch the host holds", class'CoopTacticalNet'.default.PendingSwitchSlot, -1);
}
