// The host's welcome and mod list come before the engine's join (OnPlayerJoined), which travels on another channel:
// with packets out of order the guest's network manager has no client connection yet. The guest says hello and answers
// the mod list once the join comes, once each (run 20261208-105538-test_shared_link[lag20]-b915vrbv: no hello, and the
// host waited for one for good).
// Break: CoopJoin's welcome handler drops a welcome that comes before the join, or CoopModCheck.Compare answers before
// it.
class CoopTest_WelcomeBeforeJoin extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local CoopModCheck Check;
	local array<byte> NoParams, Hello;
	local UniqueNetId NoId;

	Net = TestNet();
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopModCheck'.default.TestAnswerDelay = 0;
	class'CoopJoin'.default.JoinNonce = 7;
	Join = new class'CoopJoin';
	Check = new class'CoopModCheck';
	Check.Incoming = class'CoopModCheck'.static.CheckedList();
	Check.IncomingExpected = Check.Incoming.Length;

	Join.OnRemoteCommand("CoopWelcome", NoParams);
	Check.Compare();
	ExpectInt("hellos before the join", Net.Count("CoopHello"), 0);
	ExpectInt("mod answers before the join", Net.Count("CoopModsResult"), 0);

	Net.bClientConnection = true;
	Join.OnPlayerJoined("", "127.0.0.1", NoId, false);
	ExpectInt("hellos after the join", Net.Count("CoopHello"), 1);
	Hello = Net.LastParams("CoopHello");
	if (Hello.Length >= 4)
	{
		ExpectInt("the hello's nonce", class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Hello), 7);
	}
	ExpectInt("mod answers after the join", Net.Count("CoopModsResult"), 1);

	Join.OnPlayerJoined("", "127.0.0.1", NoId, false);
	ExpectInt("hellos after a second join", Net.Count("CoopHello"), 1);
	ExpectInt("mod answers after a second join", Net.Count("CoopModsResult"), 1);
}
