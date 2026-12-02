// With 3-4 players the host sends a guest's batches on to the other guests only once that guest has given control
// away: sent back to the holder, they would overwrite its newer frames.
// Break: the host sends a guest's batch on at once.
class CoopTest_GuestBatchWaitsForHandOver extends CoopScriptTest;

function Run()
{
	local CoopSession Session;
	local XComGameState Frame;
	local XComGameState_BaseObject Changed;

	TestNet();
	Session = new class'CoopSession';
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.HolderSlot = 1;
	Frame = NewFrame();
	Changed = Frame.CreateNewStateObject(class'XComGameState_Objective');
	Submit(Frame);
	Session.OnReceiveMergeGameState(Frame);
	ExpectInt("objects in the host's next batch while player 1 holds control",
		class'CoopSession'.default.BatchObjects.Length, 0);
	class'CoopSession'.default.LastRemoteFrameTime = -100;    // the giver's batch came in a while ago

	Session.OnRemoteCommand("CoopBatonGrant", GrantParams(2, 0, 1));
	Expect(class'CoopSession'.default.bHasBaton, "the host did not take its grant");
	ExpectInts("objects in the host's next batch", class'CoopSession'.default.BatchObjects, Ints(Changed.ObjectID));
}
