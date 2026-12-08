// The host's welcome and mod list come before the engine's join (OnPlayerJoined), which travels on another channel:
// with packets out of order the guest has a client connection, but its network manager has no connection in
// Connections yet, and a remote command sent then goes to nobody. The guest says hello and answers the mod list once
// the join comes, once each (run 20261208-112015-test_shared_link[lag60]-a10bg_pq: the hello sent at the welcome
// never left, and the host waited for one for good).
// Break: CoopJoin's welcome handler sends its hello before the join, or CoopModCheck.Compare answers before it.
class CoopTest_WelcomeBeforeJoin extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local CoopModCheck Check;
	local array<byte> NoParams, Hello;
	local UniqueNetId NoId;

	Net = TestNet();
	Net.bClientConnection = true;    // CreateClient made the client connection; the join has not come
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 0;
	class'CoopModCheck'.default.TestAnswerDelay = 0;
	class'CoopJoin'.default.JoinNonce = 7;
	class'CoopJoin'.default.bHelloDue = false;
	class'CoopModCheck'.default.bAnswerAtJoin = false;
	Join = new class'CoopJoin';
	Check = new class'CoopModCheck';
	Check.Incoming = class'CoopModCheck'.static.CheckedList();
	Check.IncomingExpected = Check.Incoming.Length;

	Join.OnRemoteCommand("CoopWelcome", NoParams);
	Check.Compare();
	ExpectInt("hellos before the join", Net.Count("CoopHello"), 0);
	ExpectInt("mod answers before the join", Net.Count("CoopModsResult"), 0);

	Net.Connections.Add(1);    // the engine's join adds the host's connection before the PlayerJoined delegates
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
