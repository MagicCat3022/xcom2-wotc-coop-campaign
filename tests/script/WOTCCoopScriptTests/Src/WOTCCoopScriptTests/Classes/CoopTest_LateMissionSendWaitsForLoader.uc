// Players 1 and 2 acknowledged the mission history at the mission's start. Player 2's game quits and starts again, and
// joins the running mission. The host sends the mission history again; player 1 plays the mission and acknowledges
// that send with "CoopHistoryAck", never with "CoopMissionHistoryAck". The send waits only for player 2, and player 2's
// ack is the last one, after which the host tells it to load the map ("CoopLoadMission").
// Break: HostSendMission waits for every connected guest, or SlotJoined keeps a rejoining guest's note that it holds
// the mission's history.
class CoopTest_LateMissionSendWaitsForLoader extends CoopScriptTest;

function Run()
{
	local CoopTacticalNet Net;

	HostInMission();
	class'CoopJoin'.default.bGateJoinOnMods = false;
	Net = new class'CoopTacticalNet';
	class'CoopRole'.static.SlotConnected(1, -1);
	class'CoopRole'.static.SlotConnected(2, -1);
	class'CoopTacticalNet'.static.HostSendMission();
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));

	class'CoopRole'.default.RollToken = 1;
	class'CoopRole'.default.RollReplies = Ints(1);
	class'CoopRole'.static.RollCallDone();
	class'CoopRole'.static.SlotConnected(2, -1);
	class'CoopTacticalNet'.static.HostSendMission();
	ExpectInts("guests the mission history waits for", class'CoopTacticalNet'.default.MissionAckSlots, Ints(2));

	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));
	ExpectInt("acks the mission history still waits for", class'CoopTacticalNet'.default.MissionAckSlots.Length, 0);
}
