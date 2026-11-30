// The holder's want is the frame of its newest batch, and the next batch's while frames wait to be sent: a follower
// does not show a change the batch it has merged does not carry yet.
// Break: CoopFollow.Want leaves out the frames waiting in CoopSession.BatchObjects.
class CoopTest_FollowWantPendingFrames extends CoopScriptTest;

function Run()
{
	class'CoopSession'.default.LastBatchFrame = 50;
	class'CoopSession'.default.BatchObjects.Length = 0;
	ExpectInt("want with no frames waiting", class'CoopFollow'.static.Want(), 50);

	class'CoopSession'.default.BatchObjects = Ints(7);
	ExpectInt("want while frames wait", class'CoopFollow'.static.Want(), 51);
	class'CoopSession'.default.BatchObjects.Length = 0;
}
