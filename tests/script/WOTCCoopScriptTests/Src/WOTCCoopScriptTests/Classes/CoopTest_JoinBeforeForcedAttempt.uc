// On a local link the engine's join can come before the tick that forces the guest's connection attempt. The join
// answers the attempt, so ConnectAnswerSeconds later the guest still holds its connection and starts no new attempt
// (run 20261208-152113-test_relay_rejoin-_f9vvnjj: the guest joined at 14.91, played its turn, and dropped the working
// connection at 45.78 with "the host did not answer the connection attempt in 30 s").
// Break: CoopLink.Tick's forced attempt starts the answer clock (AttemptAt) in place of TryConnect.
class CoopTest_JoinBeforeForcedAttempt extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopJoin Join;
	local UniqueNetId NoId;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 1000;
	class'CoopRole'.default.bIgnoreRollCalls = false;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopLink'.default.GuestPort = 7778;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bForcePending = false;
	class'CoopLink'.default.AttemptAt = 0;
	Join = new class'CoopJoin';

	class'CoopLink'.static.TryConnect();
	Net.bClientConnection = true;    // CreateClient made the client connection
	Net.Connections.Add(1);    // the engine's join adds the host's connection before the PlayerJoined delegates
	Join.OnPlayerJoined("", "127.0.0.1", NoId, false);
	class'CoopLink'.static.Tick();    // the forced attempt, after the join
	ExpectInt("forced attempts left", int(class'CoopLink'.default.bForcePending), 0);

	class'CoopMissionLoading'.default.TestClock += int(class'CoopLink'.default.ConnectAnswerSeconds) + 1;
	class'CoopLink'.static.Tick();
	ExpectInt("answer clock after the join", class'CoopLink'.default.AttemptAt, 0);
	ExpectInt("client connection kept", int(Net.bClientConnection), 1);

	class'CoopMissionLoading'.default.bTestClock = false;
	class'CoopLink'.default.GuestHost = "";
}
