// The host's load from the pause menu does not start after its server closed for it (a question cancelled, a save that
// fails to read): the server opens again on this map, and the host waits for the guest of the load as after a load.
// Break: UIScreenListener_CoopPauseMenu.WatchLoad or CoopLink.HostReopenAfterFailedLoad leaves the server closed, or the
// host does not wait for the guest of the load.
class CoopTest_HostLoadFailedReopens extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopTest_HostLoadWaitsForGuests'.static.HostLoading(Net, Ints(1));
	class'CoopLink'.static.HostCloseForLoad();
	class'CoopLink'.static.HostReopenAfterFailedLoad();
	ExpectInt("servers opened after the load that did not start", Net.ServersOpened, 1);
	Expect(Net.HasServerConnection(), "the server stays closed after the load that did not start");
	Expect(!class'CoopLink'.default.bLoadClosed, "the server still counts as closed for a load");
	ExpectInts("guests the host waits for", class'CoopLink'.default.MissionSlots, Ints(1));
	Expect(class'CoopLink'.default.bCampaignWait, "the host does not wait for the guest of the load");
}
