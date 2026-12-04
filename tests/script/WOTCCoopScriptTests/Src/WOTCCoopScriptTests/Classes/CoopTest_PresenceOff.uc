// The player whose turn it is sends "off" once when the turn ends: the marks on the watcher go at once, not when the
// presence goes stale (4 s). An "off" of another player than the one shown leaves the marks alone.
// Break: Receive keeps the slot on "off", or ends the presence of whichever player sends it.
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
	local int Slot;

	HostInMission();
	class'CoopPresence'.default.Slot = -1;
	Listener = new class'CoopPresence';
	Send(Listener, 1, "7,96,96,0,0,0,96,96,0,0,0,0,-");
	Expect(class'CoopPresence'.static.Current(Slot), "the presence is current");
	Send(Listener, 2, class'CoopPresence'.static.Encode(0, vect(0, 0, 0), class'CoopPresence'.const.DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
	Expect(class'CoopPresence'.static.Current(Slot), "player 3 ending its own presence leaves player 2's");
	Send(Listener, 1, class'CoopPresence'.static.Encode(0, vect(0, 0, 0), class'CoopPresence'.const.DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
	Expect(!class'CoopPresence'.static.Current(Slot), "the presence ends at once on off");
}
