// The host's merge goes to every guest, and its next batch waits until each of them answered "CoopMergeAck" or left: a
// guest still taking the merge gets no "CoopAlign" and merge of the next batch on top of it.
// Break: CoopSession takes the first guest's "CoopMergeAck" as every guest's (the host sent its squad change while
// guest C still took the whole campaign; C compared the campaign with the squad change's fingerprint, run
// 20261209-194437-test_debrief_three-720sy_zu, Launch-C.log: DESYNC).
class CoopTest_HostMergeWaitsForEveryGuest extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;
	local XComGameState Frame;
	local int First, Second;

	Net = TestNet();
	Net.bServerConnection = true;
	HostRuleset();
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.bHasBaton = true;
	class'CoopRoster'.default.LoadingFlags.Length = 0;    // both guests are on the Avenger: no merge is held
	class'CoopRoster'.default.JoiningConnections = 0;
	class'CoopSession'.default.bMergeInFlight = false;
	Session = new class'CoopSession';

	Frame = NewFrame();
	First = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Second = AddObjective(Frame, eObjectiveState_InProgress).ObjectID;
	Submit(Frame);

	class'CoopSession'.default.BatchObjects = Ints(First);
	class'CoopSession'.static.FlushBatch();
	ExpectInt("merges sent with the first batch", Net.MergesSent, 1);

	Session.OnRemoteCommand("CoopMergeAck", IntParam(1));
	class'CoopSession'.default.BatchObjects = Ints(Second);
	class'CoopSession'.static.FlushBatch();
	ExpectInt("merges sent while player 2 had not answered the first", Net.MergesSent, 1);

	Session.OnRemoteCommand("CoopMergeAck", IntParam(2));
	class'CoopSession'.static.FlushBatch();
	ExpectInt("merges sent once both guests answered", Net.MergesSent, 2);

	// a guest that left answers no merge: the one that stays is enough
	class'CoopSession'.default.BatchObjects = Ints(First);
	Session.OnRemoteCommand("CoopMergeAck", IntParam(1));
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopSession'.static.FlushBatch();
	ExpectInt("merges sent after player 2 left", Net.MergesSent, 3);

	class'CoopSession'.default.bHasBaton = false;
	class'CoopSession'.default.bMergeInFlight = false;
	class'CoopSession'.default.MergeAckSlots.Length = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
