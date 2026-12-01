// With 3 players, the connection of player 1, who holds control, closes while player 2 stays; player 1's game dropped
// control at its own close. It reconnects before the roll call ends and counts as present, so the roll call finds nobody
// gone. The host took control at the close and told the guests ("CoopBatonTaken").
// Break: the host leaves control to the roll call when the guest with control closes: nobody holds control, and other
// guests' requests get "not mine".
class CoopTest_HolderReconnectsDuringRollCall extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopSession Session;
	local CoopJoin Join;

	Net = TestNet();
	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	Session = new class'CoopSession';
	Join = new class'CoopJoin';
	Net.AddNotifyConnectionClosedDelegate(Join.OnConnectionClosed);
	Net.AddNotifyConnectionClosedDelegate(Session.OnConnectionClosed);
	Connect(Join, 11);
	Hello(11, 1);
	Connect(Join, 21);
	Hello(21, 2);
	BatonPlayers(0, Ints(1, 2));
	class'CoopSession'.default.bMirrorClient = false;
	class'CoopSession'.default.HolderSlot = 1;

	EngineCloses(0);
	Connect(Join, 11);
	Hello(11, 1);
	class'CoopRole'.default.RollReplies.AddItem(2);
	class'CoopRole'.static.RollCallDone();
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1, 2));
	Expect(class'CoopSession'.default.bHasBaton, "the host does not hold control");
	ExpectInt("\"CoopBatonTaken\" sent", Net.Count("CoopBatonTaken"), 1);
}
