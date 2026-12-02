// With 3-4 players a guest's "CoopScanStopped" reaches only the host: when control goes to another guest, the host
// passes it on as it came and shows no toast.
// Break: the host drops a scan notice that names another player: that guest gets no toast.
class CoopTest_ScanStoppedPassedOn extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local CoopGeoWatch Watch;

	Net = TestNet();
	Watch = new class'CoopGeoWatch';
	BatonPlayers(0, Ints(1, 2));

	Watch.OnRemoteCommand("CoopScanStopped", IntParams(Ints(1, 2, class'CoopSession'.const.REQUEST_ASK, 0, 0)));
	ExpectInts("the notice passed on (giver, receiver, kind, soldier, work)", Net.LastInts("CoopScanStopped"),
		Ints(1, 2, class'CoopSession'.const.REQUEST_ASK, 0, 0));
	ExpectStr("toasts", Toasts(), "");
}
