// A closed connection stops a send, which goes on at the next join from what the host answered, also after the
// planned close of a mission build. A close that is no mission build makes the next join send this session's lines
// with no request; a planned close with no send under way sends nothing.
// Break: CoopGuestLogLink.HostLost forgets the stopped send or the drop, or treats a mission build's close as a drop.
class CoopTest_GuestLogAfterDrop extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local array<string> Heads, Texts;
	local int Chunk;

	Chunk = class'CoopGuestLogLink'.const.CHUNK_CHARS;
	Net = TestNet();
	GuestLogGuest(Net);
	KeepGuestLines(40, 100);
	class'CoopGuestLogLink'.static.Want(class'CoopGuestLogLink'.const.KIND_ASKED);
	class'CoopGuestLogLink'.static.Pump();
	AnswerGuestChunks(2);
	class'CoopGuestLogLink'.static.HostLost(true);    // a mission build's close
	Net.bClientConnection = false;
	Net.Sent.Length = 0;
	class'CoopGuestLogLink'.static.Pump();
	ExpectInt("chunks sent without a connection", Net.Count("CoopLogChunk"), 0);
	Net.bClientConnection = true;
	class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
	GuestChunks(Net, Heads, Texts);
	ExpectStr("the first chunk after the rejoin", Heads.Length > 0 ? Left(Heads[0], InStr(Heads[0], " ")) : "none", string(2 * Chunk));

	// a drop with nothing asked: the next join sends from what the host has
	GuestLogGuest(Net);
	KeepGuestLines(5, 100);
	class'CoopGuestLog'.default.AckedTo = 400;
	class'CoopGuestLogLink'.static.HostLost(false);
	Net.Sent.Length = 0;
	class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
	GuestChunks(Net, Heads, Texts);
	ExpectStr("the first chunk after a drop", Heads.Length > 0 ? Heads[0] : "none",
		"400 1/1" @ class'CoopGuestLogLink'.const.KIND_DROP);

	// a mission build's close
	GuestLogGuest(Net);
	KeepGuestLines(5, 100);
	class'CoopGuestLogLink'.static.HostLost(true);
	Net.Sent.Length = 0;
	class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
	ExpectInt("chunks sent after a planned close", Net.Count("CoopLogChunk"), 0);
}
