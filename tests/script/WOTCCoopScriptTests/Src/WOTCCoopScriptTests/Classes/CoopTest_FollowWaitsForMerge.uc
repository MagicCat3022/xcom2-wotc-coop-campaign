// A follower opens a screen only once the merge with the holder's changes has landed: after "CoopAlign" announces the
// batch the follow message wants, nothing opens; after the merge, the screen opens.
// Break: CoopSession takes the batch as applied at "CoopAlign" instead of at the merge.
class CoopTest_FollowWaitsForMerge extends CoopScriptTest;

function Run()
{
	local array<CoopFollow.FollowEntry> Chain;
	local array<byte> AlignParams;
	local CoopSession Session;
	local CoopFollow Listener;
	local XComGameState Frame;
	local int Index;

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSession'.default.bGrantPending = false;
	class'CoopSession'.default.PendingBatch = 0;
	class'CoopSession'.default.AppliedBatch = 0;
	class'CoopFollow'.default.bFollowing = false;
	class'CoopFollow'.default.bHasLatest = false;
	class'CoopFollow'.static.Start(1);

	Session = new class'CoopSession';
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(120, AlignParams);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("", AlignParams);
	Session.OnRemoteCommand("CoopAlign", AlignParams);
	Chain.AddItem(class'CoopFollow'.static.NewEntry('UIFacility_Labs'));
	Listener = new class'CoopFollow';
	Listener.OnRemoteCommand("CoopFollow", class'CoopFollow'.static.Pack(1, 120, 3, "", Chain));
	ExpectStr("next change before the merge", string(class'CoopFollow'.static.NextChange(Index)), "Wait");

	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_Objective');
	Submit(Frame);
	Session.OnReceiveMergeGameState(Frame);
	ExpectStr("next change after the merge", string(class'CoopFollow'.static.NextChange(Index)), "Open");
	ExpectInt("entry to open", Index, 0);
	class'CoopFollow'.static.StopFollowing("test");
}
