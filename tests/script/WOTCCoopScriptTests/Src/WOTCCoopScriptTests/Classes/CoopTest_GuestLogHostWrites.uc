// The host answers each chunk with the sender's slot, session and the chunk's number, and once the last chunk of a
// send the host asked for is in it shows a toast; a send the guest makes by itself (after a reconnect, or the lines of
// a previous game) shows none. It writes the guest's text only as base64 of its UTF-8, so no guest line reads as one of
// its own. It counts each whole log once (LogsIn, the harness's @waitguestlogs).
// Break: CoopGuestLogLink.Received answers another number, shows a toast for a send the host did not ask for, counts a
// log before its last chunk, or Base64 writes a character outside ASCII as one byte.
class CoopTest_GuestLogHostWrites extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local array<byte> Params;
	local int Feeds;

	Net = TestNet();
	BatonPlayers(0, Ints(1));
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 1000;
	class'CoopGuestLogLink'.default.RecvSession.Length = 0;
	class'CoopGuestLogLink'.default.LogsIn = 0;
	ExpectStr("Base64 of Mueller and a line feed", class'CoopGuestLogLink'.static.Base64("M" $ Chr(252) $ "ller" $ Chr(10), Feeds), "TcO8bGxlcgo=");
	ExpectInt("line feeds", Feeds, 1);
	ExpectStr("Base64 of U+4E2D", class'CoopGuestLogLink'.static.Base64(Chr(0x4E2D), Feeds), "5Lit");
	ExpectStr("Base64 of 'ab'", class'CoopGuestLogLink'.static.Base64("ab", Feeds), "YWI=");

	class'CoopGuestLogLink'.static.Received(1, "20261207-120000", 0, 1, 2, class'CoopGuestLogLink'.const.KIND_ASKED, "first line" $ Chr(10));
	Params = Net.LastParams("CoopLogAck");
	ExpectInt("the answer's slot", class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params), 1);
	ExpectStr("the answer's session", class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params), "20261207-120000");
	ExpectInt("the answer's chunk", class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params), 1);
	ExpectStr("toasts before the last chunk", Toasts(), "");
	ExpectInt("whole logs before the last chunk", class'CoopGuestLogLink'.default.LogsIn, 0);
	class'CoopGuestLogLink'.static.Received(1, "20261207-120000", 11, 2, 2, class'CoopGuestLogLink'.const.KIND_ASKED, "second line" $ Chr(10));
	ExpectInt("answers", Net.Count("CoopLogAck"), 2);
	ExpectText("the toast once the asked log is in", Toasts(), "log arrived: 2 lines");
	ExpectInt("whole logs once the last chunk is in", class'CoopGuestLogLink'.default.LogsIn, 1);

	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopGuestLogLink'.static.Received(1, "20261207-120000", 23, 1, 1, class'CoopGuestLogLink'.const.KIND_DROP, "third line" $ Chr(10));
	class'CoopGuestLogLink'.static.Received(1, "20261207-110000", 0, 1, 1, class'CoopGuestLogLink'.const.KIND_PREVIOUS, "old line" $ Chr(10));
	ExpectInt("answers to the sends the guest made by itself", Net.Count("CoopLogAck"), 4);
	ExpectStr("toasts for the sends the guest made by itself", Toasts(), "");
	ExpectInt("whole logs after the guest's own sends", class'CoopGuestLogLink'.default.LogsIn, 3);
}
