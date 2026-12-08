// The frame guard after a rollback (design v2, 4.4; risk O3). CoopSession.OnNewGameState handles a frame once, by its
// history index, and a rollback frees the indices of the guest's own frames. A guest ahead of the host (two local frames
// of its own screens, past the host's batch frame) gets no padding: the batch lands in the guest's current frame, and the
// guest applies its order again in the very index its click's frame had. The rollback lowers the guard, so that frame is
// handled too (it counts as a local frame of a guest without control).
// Break: the rollback keeps the guard at the click's frame (the frame applied again is skipped).
class CoopTest_OptimismGuardLowered extends CoopOptimismFixture;

function Run()
{
	local int Handled, ClickFrame;

	HostSide();
	HostEquip(Ann, Spare.ObjectID);
	TakeBatch();

	GuestSide();
	`XCOMHISTORY.RegisterOnNewGameStateDelegate(Session.OnNewGameState);
	Submit(NewFrame());
	Submit(NewFrame());
	Click(Spare.ObjectID);
	ClickFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
	Expect(ClickFrame - 1 >= HostFrame, "the guest's frame" @ (ClickFrame - 1) @ "is not past the host's batch frame" @ HostFrame);
	Align(Ints(0));
	Handled = class'CoopSession'.default.LocalFramesWithoutBaton;
	Merge();
	ExpectInt("the frame of the order applied again", `XCOMHISTORY.GetCurrentHistoryIndex(), ClickFrame);
	ExpectInt("frames handled after the batch", class'CoopSession'.default.LocalFramesWithoutBaton, Handled + 1);
	`XCOMHISTORY.UnRegisterOnNewGameStateDelegate(Session.OnNewGameState);
}
