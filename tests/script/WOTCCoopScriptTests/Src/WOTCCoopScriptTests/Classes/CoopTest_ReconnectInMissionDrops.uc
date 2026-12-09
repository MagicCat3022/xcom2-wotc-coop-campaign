// In a mission, the connection of guest 1, which watches the mission, closes, and its game says hello again before the
// roll call for that connection ends: a guest that leaves a host which does not hear it is back about 6 s after its
// close, and the roll call ends 6 to 7 s after it. Its game left the mission map with the connection, so its soldiers
// wait for it in a drop wait, as when its hello comes after the roll call, and once it watches the mission again the
// host is told that it is back.
// Break: CoopJoin.AnswerHello counts the game as present while the roll call runs: its join starts a launch wait
// ("joined the running mission"), and no "is back" comes (run 20261209-054705-test_heartbeat_guest_unheard-vpmnosh_).
class CoopTest_ReconnectInMissionDrops extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local CoopDropWait Listener;
	local CoopRoster Roster;
	local CoopTacticalNet TacticalNet;

	Net = TestNet();
	HostInMission();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	Join = new class'CoopJoin';
	Listener = new class'CoopDropWait';
	Roster = new class'CoopRoster';
	TacticalNet = new class'CoopTacticalNet';
	Net.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	class'CoopLink'.default.bMissionRunning = true;
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));

	EngineCloses(0);
	Connect(Join, 11);
	Hello(11, 1);
	Expect(class'CoopDropWait'.static.InDropWait(1), "the guest that left the mission with its connection is in no drop wait");
	class'CoopRole'.static.RollCallDone();
	ExpectInts("guest slots connected after the roll call", class'CoopRole'.default.ConnectedSlots, Ints(1));
	Expect(class'CoopDropWait'.static.InDropWait(1), "the roll call's end ended the drop wait");

	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopTacticalNet'.default.MissionAckSlots = Ints(1);
	TacticalNet.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));
	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the wait goes on after the guest watches the mission");
	ExpectText("toasts once the guest watches the mission again", Toasts(), " is back");
}
