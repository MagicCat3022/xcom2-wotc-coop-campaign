// In a shared turn several players send their presence at once: each keeps its own marks, and the presence of one does
// not move the marks of another (three players, live game 2026-12-05 had two).
// Break: Receive keeps one presence for every player (the last sender's fields show under both names), or an "off"
// ends every player's.
class CoopTest_PresenceTwoPlayers extends CoopScriptTest;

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
	local array<vector> Points;

	HostInMission();
	class'CoopPresence'.default.Received.Length = 0;
	Listener = new class'CoopPresence';
	Send(Listener, 1, "7,96,96,0,1,0,96,96,0,0,0,0,96:96:0;192:96:0");
	Send(Listener, 2, "8,480,480,0,0,0,384,384,0,0,0,0,-");
	Expect(class'CoopPresence'.static.Current(1), "player 1's presence is current");
	Expect(class'CoopPresence'.static.Current(2), "player 2's presence is current too");
	ExpectInt("player 1's soldier", class'CoopPresence'.static.Of(1).Unit, 7);
	ExpectInt("player 1 plans a move", class'CoopPresence'.static.Of(1).Doing, class'CoopPresence'.const.DO_MOVE);
	ExpectInt("player 2's soldier", class'CoopPresence'.static.Of(2).Unit, 8);
	ExpectInt("player 2's cursor", int(class'CoopPresence'.static.Of(2).Cursor.X), 480);
	Send(Listener, 2, class'CoopPresence'.static.Encode(0, vect(0, 0, 0), class'CoopPresence'.const.DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
	Expect(!class'CoopPresence'.static.Current(2), "player 2's presence ends on its off");
	Expect(class'CoopPresence'.static.Current(1), "player 1's stays");
	Points = class'CoopPresence'.static.ParsePath(class'CoopPresence'.static.Of(1).Path);
	ExpectInt("with its own path", Points.Length, 2);
}
