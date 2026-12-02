// The holder's prompt pauses its scan: the dialog takes the focus from the Geoscape (CoopGeoWatch.NoteScanPause). The
// holder hands control over, so the paused scan stops for good, and the holder's toast says why.
// Break: CoopGeoWatch.StopScan ignores the scan the prompt paused: no toast, and the scan seems to stop by itself.
class CoopTest_PromptPausedScanStops extends CoopScriptTest;

function Run()
{
	TestNet();
	BatonPlayers(0, Ints(1));
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopSession'.default.bHasBaton = true;
	class'CoopBatonPrompt'.default.bOpen = true;
	class'CoopBatonPrompt'.default.AskingSlot = 1;
	class'CoopBatonPrompt'.default.AskingKind = class'CoopSession'.const.REQUEST_SOLDIER;
	class'CoopBatonPrompt'.default.AskingSoldier = 0;
	class'CoopBatonPrompt'.default.AskingWork = class'CoopActivity'.const.WORK_LOADOUT;
	class'CoopGeoWatch'.default.bScanPaused = true;

	class'CoopBatonPrompt'.static.Answer(true);
	ExpectText("toasts", Toasts(), "Your scan stopped: Bob has control for a soldier's loadout");
	Expect(!class'CoopGeoWatch'.default.bScanPaused, "the paused scan is still noted after the handover");
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
