// A guest's game that joined during a mission has not entered the Avenger in its process. The host closes the connection
// for its return to the Avenger: the guest keeps no control. Back on the Avenger and connected again, it sends none of
// the frames its own game writes there. With control, it sent them with the host's campaign as it was when the guest got
// it, and they went over the host's newer campaign: the host's XComHQ named the finished mission again (runs
// 20261201-181853-test_guide_campaign-xglb_tvi, 20261202-041851-test_guide_campaign-ufxe3yal).
// Break: CoopSession.OnConnectionClosed tells a guest's close from the host's by whether this game entered the Avenger
// (the removed bMirrorClient): the guest takes control at the close, then batches its frames and sends them.
class CoopTest_MissionJoinerTakesNoControl extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;
	local XComGameState Frame;

	Net = TestNet();
	BatonPlayers(1);
	// the guest's game in the mission: the host's address, the slot the host gave, the connection to the host
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopRole'.default.AssignedSlot = 1;
	Net.bClientConnection = true;
	Net.Connections.Length = 1;
	Session = new class'CoopSession';
	Net.AddNotifyConnectionClosedDelegate(Session.OnConnectionClosed);

	EngineCloses(0);
	Expect(!class'CoopSession'.default.bHasBaton, "the guest took control at the host's close for the return");

	// back on the Avenger, connected again: a frame of its own game
	class'CoopSession'.default.LastHandledFrame = 0;
	class'CoopSession'.default.bApplyingRemote = false;
	Frame = NewFrame();
	AddObjective(Frame, eObjectiveState_InProgress);
	Submit(Frame);
	Session.OnNewGameState(Frame);
	ExpectInt("objects in the guest's batch", class'CoopSession'.default.BatchObjects.Length, 0);
	class'CoopSession'.static.FlushBatch();
	ExpectInt("merge states the guest sent", Net.MergesSent, 0);
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.AssignedSlot = 0;
}
