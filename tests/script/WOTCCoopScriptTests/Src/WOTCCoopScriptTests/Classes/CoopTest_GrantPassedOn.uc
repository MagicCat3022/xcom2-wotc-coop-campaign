// A guest's grant to another guest reaches only the host. Once the giver's frames are in, the host puts the giver's
// batches in its next batch (they reached only the host) and passes the grant on; it does not take control itself.
// Break: the host passes the grant on without the giver's batches: the receiver waits GrantResyncSeconds for them and
// resyncs.
class CoopTest_GrantPassedOn extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;
	local XComGameState Frame;
	local XComGameState_BaseObject Changed;

	Net = TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 1;
	Frame = NewFrame();
	Changed = Frame.CreateNewStateObject(class'XComGameState_Objective');
	Submit(Frame);
	Session.OnReceiveMergeGameState(Frame);
	class'CoopSession'.default.LastRemoteFrameTime = -100;    // the giver's batch came in a while ago

	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(2, 2, 1));
	ExpectInt("the player the passed grant names", Net.GrantReceiver(), 2);
	Expect(!class'CoopSession'.default.bHasBaton, "the host took the grant to player 2");
	ExpectInts("objects in the host's next batch", class'CoopSession'.default.BatchObjects, Ints(Changed.ObjectID));
}
