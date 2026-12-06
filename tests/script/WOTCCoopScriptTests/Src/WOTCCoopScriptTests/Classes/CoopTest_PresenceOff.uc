// A player sends "off" once when its turn ends: its marks on the watcher go at once, not when the presence goes stale
// (4 s). Another player's "off" leaves the marks of this one alone.
// Break: Receive keeps the presence on "off", or ends the presence of another player than the one that sends it.
class CoopTest_PresenceOff extends CoopScriptTest;

function Send(CoopPresence Listener, int FromSlot, string Encoded)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Encoded, Params);
	Listener.OnRemoteCommand("CoopPresence", Params);
}

function Run()
{
	local CoopPresence Listener;

	HostInMission();
	class'CoopPresence'.default.Received.Length = 0;
	Listener = new class'CoopPresence';
	Send(Listener, 1, "7,96,96,0,0,0,96,96,0,0,0,0,-");
	Expect(class'CoopPresence'.static.Current(1), "the presence is current");
	Send(Listener, 2, class'CoopPresence'.static.Encode(0, vect(0, 0, 0), class'CoopPresence'.const.DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
	Expect(class'CoopPresence'.static.Current(1), "player 3 ending its own presence leaves player 2's");
	Send(Listener, 1, class'CoopPresence'.static.Encode(0, vect(0, 0, 0), class'CoopPresence'.const.DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
	Expect(!class'CoopPresence'.static.Current(1), "the presence ends at once on off");
}
