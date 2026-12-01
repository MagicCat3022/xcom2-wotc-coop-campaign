// Player 2 rejoins the running mission while the host holds its mission send (a connection has not logged in yet).
// Player 1 ends its turn, and the host relays its frames to both guests. Player 2, still outside the mission,
// acknowledges the relay with "CoopMissionHistoryAck". The held send then goes out and waits for player 2's ack, after
// which the host tells player 2 to load the map.
// Break: the host notes every "CoopMissionHistoryAck" in a mission as its guest holding the mission's history
// (CoopDropWait.NoteMissionAck), so the send waits for nobody and player 2 is never told to load the map.
class CoopTest_RelayAckBeforeMissionSend extends CoopScriptTest;

function Run()
{
	local CoopTacticalNet Net;

	HostInMission();
	class'CoopJoin'.default.bGateJoinOnMods = false;
	Net = new class'CoopTacticalNet';
	class'CoopRole'.static.SlotConnected(1, -1);
	class'CoopTacticalNet'.static.HostSendMission();
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));

	class'CoopRole'.static.SlotConnected(2, -1);
	class'CoopTacticalNet'.default.RelayAckSlots = Ints(1, 2);
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(2));
	class'CoopTacticalNet'.static.HostSendMission();
	ExpectInts("guests the mission history waits for", class'CoopTacticalNet'.default.MissionAckSlots, Ints(2));
}
