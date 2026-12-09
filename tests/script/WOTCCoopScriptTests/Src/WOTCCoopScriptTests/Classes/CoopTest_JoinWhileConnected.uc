// A guest plays as player 1 in host A's campaign (a connection to 127.0.0.1:7778) when a join to host C (127.0.0.1:7878)
// starts: the test bot's @connect, or a Steam invite accepted in the campaign (CoopSteamJoin). The engine holds one
// client connection: CreateClient failed with "WinSock: binding to port 0 failed (10022)", the join kept trying C, and
// once the exit to the main menu had closed A's connection, the join's retry took the main menu into C's campaign (run
// 20261208-205905-test_recenthosts-guzrntwd, B at 37.02, 42.37 and 46.19). On A's map the join makes no attempt and
// keeps A's connection, and after A's close nothing connects this game to C. On the main menu a join to C replaces a
// join to A that A has not answered: A's attempt closes before C's starts.
// Break: CoopLink.GuestConnect calls TryConnect with a client connection open, or closes A's connection on A's map.
class CoopTest_JoinWhileConnected extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local WorldInfo WI;
	local int i;

	Net = TestNet();
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 1000;
	class'CoopRole'.default.bIgnoreRollCalls = false;
	GuestWithSlot();
	class'CoopLink'.default.GuestPort = 7778;
	class'CoopLink'.default.bGuestSteam = false;
	class'CoopLink'.default.WantSlot = 1;
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.bForcePending = false;
	class'CoopLink'.default.AttemptAt = 0;
	class'CoopMissionLoading'.default.bActive = false;
	Net.bClientConnection = true;

	class'CoopLink'.static.GuestConnect("127.0.0.1", 7878);
	ExpectInt("connection attempts on A's map", Net.ClientsCreated, 0);
	ExpectInt("A's connection", int(Net.bClientConnection), 1);
	ExpectStr("the host this game joins", class'CoopLink'.static.JoinTarget(), "127.0.0.1:7778");
	Expect(!class'CoopLink'.static.JoinUnderWay(), "a join to C is under way on A's map");

	// the exit to the main menu: A's connection closes
	Net.bClientConnection = false;
	class'CoopLink'.static.GuestLostHost(1);
	for (i = 0; i < 3; i++)
	{
		class'CoopMissionLoading'.default.TestClock += int(class'CoopLink'.default.ConnectAnswerSeconds);
		class'CoopLink'.static.Tick();
	}
	ExpectInt("connection attempts after the exit", Net.ClientsCreated, 0);

	// the main menu: a join to A that A has not answered, its attempt open, and then a join to C
	WI = class'WorldInfo'.static.GetWorldInfo();
	WI.Game = WI.Spawn(class'CoopTestShell');
	class'CoopLink'.static.GuestConnect("127.0.0.1", 7778);
	Net.bClientConnection = true;
	class'CoopLink'.static.GuestConnect("127.0.0.1", 7878);
	ExpectInt("connection attempts on the main menu", Net.ClientsCreated, 2);
	ExpectInt("A's attempt", int(Net.bClientConnection), 0);
	ExpectStr("the host this game joins on the main menu", class'CoopLink'.static.JoinTarget(), "127.0.0.1:7878");
	Expect(class'CoopLink'.static.JoinUnderWay(), "the join to C is not under way on the main menu");

	class'CoopLink'.static.GuestStop("the test ends");
	class'CoopMissionLoading'.default.bTestClock = false;
}
