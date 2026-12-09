// A log send waits while this game loads a map and while a history goes either way: it starts only once the host's
// transfer is over and this game told the host its map loaded, it stops sending chunks while this game sends a
// history, and it logs why it waits, once per reason. The way back from a mission is the busiest moment of the link:
// the host sends the campaign while the guest loads the Avenger.
// Break: CoopGuestLogLink.WaitReason ignores HostSends, bMapReady or CoopHistoryPacer.Active.
class CoopTest_GuestLogGate extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local int Window;

	Window = class'CoopGuestLogLink'.const.WINDOW;
	Net = TestNet();
	GuestLogGuest(Net);
	KeepGuestLines(40, 100);
	// the host went back to the Avenger: this game loads it while the host's campaign comes in
	class'CoopGuestLogLink'.static.MissionEnded();
	class'CoopGuestLogLink'.static.MapLoaded(false);
	class'CoopStatusLine'.static.NoteProgress(512, 2048);
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("chunks sent while the host's history comes in", Net.Count("CoopLogChunk"), 0);
	ExpectText("the wait's line", KeptLine("guest: the log send"),
		"guest: the log send (mission end) waits: the host sends a history (512 of 2048 pieces in)");
	class'CoopStatusLine'.static.NoteProgress(2048, 2048);
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("chunks sent while the map loads", Net.Count("CoopLogChunk"), 0);
	ExpectText("the next wait's line", KeptLine("guest: the log send"),
		"waits: this game has not told the host that its map loaded");
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("wait lines for one reason", CountKept("waits: this game has not told the host"), 1);
	class'CoopGuestLogLink'.static.MapLoaded(true);
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("chunks sent once both cleared", Net.Count("CoopLogChunk"), Window);
	ExpectText("the line once the wait is over", KeptLine("guest: the log send"),
		"guest: the log send (mission end) goes on; it waited: this game has not told the host that its map loaded");

	// this game's own history transfer starts in the middle of the send
	class'CoopHistoryPacer'.default.bRunning = true;
	AnswerGuestChunks(2);
	ExpectInt("chunks sent while this game sends a history", Net.Count("CoopLogChunk"), Window);
	class'CoopHistoryPacer'.default.bRunning = false;
	class'CoopGuestLogLink'.static.Tick();
	ExpectInt("chunks sent once this game's transfer is over", Net.Count("CoopLogChunk"), Window + 2);
}

// Lines of the guest's kept log that hold Part
static function int CountKept(string Part)
{
	local int i, Count;

	for (i = 0; i < class'CoopGuestLog'.default.Lines.Length; i++)
	{
		if (InStr(class'CoopGuestLog'.default.Lines[i], Part) != INDEX_NONE)
		{
			Count++;
		}
	}
	return Count;
}
