// The player who gets control while the giver's Geoscape scanned sees why the scan stopped: the giver's
// "CoopScanStopped" names the giver and the request's kind and work.
// Break: CoopGeoWatch ignores "CoopScanStopped": the receiver gets no toast, and the giver's scan seems to stop by itself.
class CoopTest_ScanStoppedToast extends CoopScriptTest;

function Run()
{
	local CoopGeoWatch Watch;

	TestNet();
	Watch = new class'CoopGeoWatch';
	BatonPlayers(1);
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");

	Watch.OnRemoteCommand("CoopScanStopped", IntParams(Ints(0, 1, class'CoopSession'.const.REQUEST_SOLDIER, 0,
		class'CoopActivity'.const.WORK_LOADOUT)));
	ExpectStr("toasts", Toasts(), "Ann's scan stopped: you have control for a soldier's loadout");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
