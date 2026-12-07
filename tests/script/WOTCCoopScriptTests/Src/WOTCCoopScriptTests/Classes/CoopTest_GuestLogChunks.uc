// The host's request makes a guest send its kept log in chunks of CHUNK_CHARS characters numbered 1/m to m/m, each at
// its offset in the stream: put together they are the kept lines with their line feeds, a line longer than a chunk
// cut between chunks included.
// Break: CoopGuestLog.Text leaves out the line feed at a line's end, or CoopGuestLogLink.SendChunk sends a chunk at
// another offset than its text's.
class CoopTest_GuestLogChunks extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopGuestLogLink Link;
	local array<string> Heads, Texts;
	local string Stream, Joined;
	local int i, Chunks, Offset;

	Net = TestNet();
	GuestLogGuest(Net);
	KeepGuestLines(3, 50);
	KeepGuestLines(1, 1000);    // longer than two chunks
	KeepGuestLines(3, 70);
	Link = new class'CoopGuestLogLink';
	Link.OnRemoteCommand("CoopLogRequest", IntParam(0));
	// the send covers the lines kept up to the request's own line
	Stream = Left(GuestStream(), class'CoopGuestLogLink'.default.SendEnd);
	ExpectText("the lines sent", Stream, "guest: the host asked for this game's log");
	Chunks = (Len(Stream) + class'CoopGuestLogLink'.const.CHUNK_CHARS - 1) / class'CoopGuestLogLink'.const.CHUNK_CHARS;
	AnswerGuestChunks(Chunks);
	GuestChunks(Net, Heads, Texts);
	ExpectInt("chunks sent", Heads.Length, Chunks);
	for (i = 0; i < Heads.Length; i++)
	{
		ExpectStr("chunk" @ (i + 1), Heads[i], Offset @ (i + 1) $ "/" $ Chunks @ class'CoopGuestLogLink'.const.KIND_ASKED);
		Offset += Len(Texts[i]);
		Joined $= Texts[i];
	}
	ExpectStr("the chunks put together", Joined, Stream);
	ExpectInt("the host has", class'CoopGuestLog'.default.AckedTo, Len(Stream));
	Expect(!class'CoopGuestLogLink'.default.bSending, "the send ended with its last answer");
}
