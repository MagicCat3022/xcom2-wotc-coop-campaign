// A guest's connection closed and the roll call that follows has not ended. A "CoopScanStopped" that still comes from it
// gives no toast to the host and is not passed on to another guest.
// Control: CoopTest_ScanStoppedPassedOn, the notice of a live guest.
// Break: CoopGeoWatch.OnRemoteCommand reads a scan notice without asking whether its giver is live.
class CoopTest_ScanStoppedFromClosedGuestIgnored extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopGeoWatch Watch;

	Net = TestNet();
	Watch = new class'CoopGeoWatch';
	BatonPlayers(0, Ints(1, 2));
	class'CoopRole'.default.ClosedSlots = Ints(1);

	Watch.OnRemoteCommand("CoopScanStopped", IntParams(Ints(1, 2, class'CoopSession'.const.REQUEST_ASK, 0, 0)));
	ExpectInt("notices passed on from a guest that is not live", Net.Count("CoopScanStopped"), 0);
	Watch.OnRemoteCommand("CoopScanStopped", IntParams(Ints(1, 0, class'CoopSession'.const.REQUEST_ASK, 0, 0)));
	ExpectStr("toasts for a notice of a guest that is not live", Toasts(), "");
	class'CoopRole'.default.ClosedSlots.Length = 0;
}
