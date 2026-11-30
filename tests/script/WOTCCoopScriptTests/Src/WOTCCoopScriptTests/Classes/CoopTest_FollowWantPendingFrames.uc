// The holder's want is the frame of its newest batch, and its current frame while frames wait to be sent: a follower
// does not show a change the batch it has merged does not carry yet. After a map load the holder has sent no batch
// (LastBatchFrame 0) while the follower's AppliedBatch is the frame of the history it loaded.
// Break: CoopFollow.Want adds 1 to LastBatchFrame for the frames waiting in CoopSession.BatchObjects.
class CoopTest_FollowWantPendingFrames extends CoopScriptTest;

function Run()
{
	local int i;

	for (i = 0; i < 3; i++)
	{
		Submit(NewFrame());
	}
	class'CoopSession'.default.LastBatchFrame = 0;
	class'CoopSession'.default.BatchObjects.Length = 0;
	ExpectInt("want with no frames waiting", class'CoopFollow'.static.Want(), 0);

	class'CoopSession'.default.BatchObjects = Ints(7);
	ExpectInt("want while frames wait (the third frame)", class'CoopFollow'.static.Want(), 2);
	class'CoopSession'.default.BatchObjects.Length = 0;
}
