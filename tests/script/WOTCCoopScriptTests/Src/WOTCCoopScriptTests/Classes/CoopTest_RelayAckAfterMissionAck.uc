// A guest that rejoined the mission gets the mission history, then a relay, and acknowledges both with
// "CoopMissionHistoryAck", in that order. Its first ack is the mission history's: the relay still waits for it, and
// the switch the host holds for the relay waits too, as the guest may not have the relayed frames yet.
// Break: the host counts an ack for the relay while the mission history waits for that guest, or counts one ack for
// both.
class CoopTest_RelayAckAfterMissionAck extends CoopScriptTest;

function Run()
{
	local CoopTacticalNet Net;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopTacticalNet'.default.MissionAckSlots = Ints(2);
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(2);
	class'CoopTacticalNet'.default.PendingSwitchSlot = 2;

	Net = new class'CoopTacticalNet';
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));
	ExpectInts("acks the relay still waits for", class'CoopTacticalNet'.default.RelayAckSlots, Ints(2));
	ExpectInt("the player whose switch the host holds", class'CoopTacticalNet'.default.PendingSwitchSlot, 2);

	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));
	ExpectInt("acks the relay still waits for", class'CoopTacticalNet'.default.RelayAckSlots.Length, 0);
	ExpectInt("the player whose switch the host holds", class'CoopTacticalNet'.default.PendingSwitchSlot, -1);
}
