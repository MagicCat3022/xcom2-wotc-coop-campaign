// A guest's send has at most WINDOW chunks out without the host's answer and sends at most CHUNKS_PER_TICK chunks in a
// second; the rest waits for answers and the next tick. Nothing goes out while a mission loads.
// Break: CoopGuestLogLink.Pump sends past the window or the second's budget, or while CoopMissionLoading is active.
class CoopTest_GuestLogWindow extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local int Window, Budget;

	Net = TestNet();
	GuestLogGuest(Net);
	KeepGuestLines(200, 100);    // about 60 chunks
	Window = class'CoopGuestLogLink'.const.WINDOW;
	Budget = class'CoopGuestLogLink'.const.CHUNKS_PER_TICK;
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopGuestLogLink'.static.Want(class'CoopGuestLogLink'.const.KIND_ASKED);
	class'CoopGuestLogLink'.static.Pump();
	ExpectInt("chunks sent while a mission loads", Net.Count("CoopLogChunk"), 0);
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopGuestLogLink'.static.Pump();
	class'CoopGuestLogLink'.static.Pump();
	ExpectInt("chunks sent with no answer", Net.Count("CoopLogChunk"), Window);
	AnswerGuestChunks(2);
	ExpectInt("chunks sent after two answers", Net.Count("CoopLogChunk"), Window + 2);
	AnswerGuestChunks(Budget);
	ExpectInt("chunks sent in the first second", Net.Count("CoopLogChunk"), Budget);
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("chunks sent once the next second began", Net.Count("CoopLogChunk"), Budget + Window);
}
