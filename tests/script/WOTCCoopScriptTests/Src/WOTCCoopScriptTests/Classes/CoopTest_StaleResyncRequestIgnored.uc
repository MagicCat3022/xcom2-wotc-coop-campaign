// A resync request from player 1, whose connection is not live, starts no resync. The same request from player 2 does.
// Break: CoopResync starts a resync for a request from a slot that is not live.
class CoopTest_StaleResyncRequestIgnored extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopResync Listener;
	local array<byte> Params;

	Net = TestNet();
	HostBeforeHellos();
	BatonPlayers(0, Ints(2));
	class'CoopResync'.default.bStarting = false;
	class'CoopResync'.default.Attempts = 0;
	Listener = new class'CoopResync';
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("test", Params);
	Listener.OnRemoteCommand("CoopResyncRequest", Params);
	Expect(!class'CoopResync'.default.bStarting, "a resync started for a player that is not live");
	ExpectInt("resyncs started", Net.Count("CoopResyncStart"), 0);

	Params.Length = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(2, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("test", Params);
	Listener.OnRemoteCommand("CoopResyncRequest", Params);
	Expect(class'CoopResync'.default.bStarting, "no resync started for a live player");
	class'CoopResync'.default.bStarting = false;
	class'CoopResync'.default.ReadySlots.Length = 0;
}
