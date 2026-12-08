// A grant that waits for a held batch stops the scan and sends the scan toasts only when it goes out, with the request's
// kind and soldier work, so the toast never comes before control does.
// Break: GrantBaton stops the scan and sends "CoopScanStopped" before the grant waits, or the waiting grant forgets the
// request's kind.
class CoopTest_ScanToastWaitsForGrant extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	BatonPlayers(0, Ints(1));
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopLink'.default.GuestHost = "";
	class'CoopTacticalNet'.default.CampaignAckSlots = Ints(1);    // the batch is held
	class'CoopSession'.default.bHasBaton = true;
	class'CoopGeoWatch'.default.bScanPaused = true;    // a scan the prompt paused stays stopped, and StopScan reports it

	class'CoopSession'.static.GrantBaton(1, class'CoopSession'.const.REQUEST_SOLDIER, 0, class'CoopActivity'.const.WORK_LOADOUT);
	ExpectInt("\"CoopScanStopped\" sent while the grant waits", Net.Count("CoopScanStopped"), 0);
	ExpectStr("toasts while the grant waits", Toasts(), "");

	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopSession'.static.FlushBatch();
	ExpectInt("\"CoopScanStopped\" sent when the grant goes out", Net.Count("CoopScanStopped"), 1);
	ExpectStr("toasts when the grant goes out", Toasts(), "Your scan stopped: Bob has command for a soldier's loadout");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
