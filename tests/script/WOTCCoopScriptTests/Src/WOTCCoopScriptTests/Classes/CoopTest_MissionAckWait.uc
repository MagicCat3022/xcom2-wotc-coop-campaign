// The host's @waitmissionack counts a guest once the host has told it to load the mission map: at its ack of the
// mission's history, not when the history goes out. A guest that takes its slot again (a rejoin) and the mission's
// reset leave it uncounted until it acknowledges a new send.
// Break: CoopHarness.GuestsWithMission counts the guests the mission's history waits for
// (CoopTacticalNet.MissionAckSlots): the wait passes before the load command, and test_mission_load_cut[return] ends
// the mission before the guest's trip to the mission map.
class CoopTest_MissionAckWait extends CoopScriptTest;

function Run()
{
	local CoopTacticalNet Net;

	HostInMission();
	class'CoopJoin'.default.bGateJoinOnMods = false;
	Net = new class'CoopTacticalNet';
	class'CoopRole'.static.SlotConnected(1, -1);
	class'CoopTacticalNet'.static.HostSendMission();
	ExpectInt("guests told to load the mission map while the history is on its way",
		class'CoopHarness'.static.GuestsWithMission(), 0);

	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));
	ExpectInt("guests told to load the mission map after player 1's ack",
		class'CoopHarness'.static.GuestsWithMission(), 1);

	class'CoopRole'.static.SlotConnected(1, -1);
	ExpectInt("guests told to load the mission map after player 1 took its slot again",
		class'CoopHarness'.static.GuestsWithMission(), 0);

	class'CoopTacticalNet'.static.HostSendMission();
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));
	ExpectInt("guests told to load the mission map after player 1's second ack",
		class'CoopHarness'.static.GuestsWithMission(), 1);
	class'CoopDropWait'.static.Reset("the mission's end");
	ExpectInt("guests told to load the mission map after the mission's reset",
		class'CoopHarness'.static.GuestsWithMission(), 0);
}
