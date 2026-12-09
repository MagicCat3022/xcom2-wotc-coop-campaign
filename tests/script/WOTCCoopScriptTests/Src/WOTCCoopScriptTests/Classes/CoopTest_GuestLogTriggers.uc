// A guest's game sends its new log lines to the host with no step by the player: at the end of a mission, when it
// opens the pause menu, when it accepts Exit to Main Menu or Quit to Desktop, and at the first join after the native
// DLL reported a crash or an unclean exit of the game before. A native event that is no crash sends nothing, and a
// host's game wants no send.
// Break: CoopGuestLogLink.MissionEnded, PauseMenu or NativeEvent want no send, or Joined forgets the crash.
class CoopTest_GuestLogTriggers extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	ExpectKind(Net, "the end of a mission", 0, class'CoopGuestLogLink'.const.KIND_MISSION);
	ExpectKind(Net, "the pause menu", 1, class'CoopGuestLogLink'.const.KIND_MENU);
	ExpectKind(Net, "the exit from the pause menu", 2, class'CoopGuestLogLink'.const.KIND_LEAVE);
	ExpectKind(Net, "the first join after a crash", 3, class'CoopGuestLogLink'.const.KIND_CRASH);
	ExpectKind(Net, "the first join after an unclean exit", 4, class'CoopGuestLogLink'.const.KIND_CRASH);
	ExpectText("the crash join's line", KeptLine("the native DLL reported"),
		"guest: the native DLL reported that the last game crashed or did not end cleanly");
	ExpectKind(Net, "a join after a native event that is no crash", 5, -1);

	// a host's game
	GuestLogGuest(Net);
	KeepGuestLines(5, 100);
	Net.bClientConnection = false;
	class'CoopGuestLogLink'.static.MissionEnded();
	class'CoopGuestLogLink'.static.PauseMenu(false);
	ExpectStr("a host's wanted send", class'CoopGuestLogLink'.default.bCurWanted ? "wanted" : "none", "none");
	Net.bClientConnection = true;
}

// Trigger Which on a guest whose map loaded and that has no send under way; Kind: the kind of the first chunk that goes
// out (-1: none goes out)
function ExpectKind(CoopTestNet Net, string What, int Which, int Kind)
{
	local array<string> Heads, Texts;

	GuestLogGuest(Net);
	KeepGuestLines(5, 100);
	Net.Sent.Length = 0;
	switch (Which)
	{
	case 0:
		class'CoopGuestLogLink'.static.MissionEnded();
		break;
	case 1:
		class'CoopGuestLogLink'.static.PauseMenu(false);
		break;
	case 2:
		class'CoopGuestLogLink'.static.PauseMenu(true);
		break;
	case 3:
		class'CoopGuestLogLink'.static.NativeEvent("crash rva=XCom2.exe+0x6d0695 code=0xc0000005 exe=steam-8270065 dump=crash-20261208-101010.dmp");
		class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
		break;
	case 4:
		class'CoopGuestLogLink'.static.NativeEvent("unclean exits=1");
		class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
		break;
	case 5:
		class'CoopGuestLogLink'.static.NativeEvent("panic in the bridge");
		class'CoopGuestLogLink'.static.Joined("127.0.0.1:1234");
		break;
	}
	class'CoopGuestLogLink'.static.MapLoaded(true);
	class'CoopGuestLogLink'.static.Tick();
	GuestChunks(Net, Heads, Texts);
	ExpectInt(What $ ": the first chunk's kind", Heads.Length > 0 ? ChunkKind(Heads[0]) : -1, Kind);
}
