// The host loads a save on the Avenger with its server kept open and player 1 connected (the quick load key, a load by
// another mod, @loadsaved): the guest is on the game played before the load. The server stays open until the word
// that the host loads a save has left, then closes, opens again, and the host waits for the guest of the load
// (CoopLink.HostLoadedKeptOpen). Break: HostLoadedGame finds the server open and does nothing (run
// 20261207-012046-test_load_kept_contexts: the guest never got the loaded mission), or the server stays closed.
class CoopTest_HostKeptLoadRejoins extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopTest_HostLoadWaitsForGuests'.static.HostLoading(Net, Ints(1));
	class'CoopLink'.static.MapUnloaded();    // the save loads: the map changes with the server open
	class'CoopLink'.static.HostLoadedGame("the Avenger");
	Expect(Net.HasServerConnection(), "the server closed in the frame the load was announced");
	Expect(class'CoopLink'.default.LoadCloseAt > 0, "no close of the server planned after a load with it open");
	class'CoopLink'.static.CloseAfterKeptLoad();
	Expect(!Net.HasServerConnection(), "the server stays open after the load");
	ExpectInts("guests of the load", class'CoopLink'.default.LoadSlots, Ints(1));
	class'CoopLink'.static.ReopenAfterKeptLoad();
	ExpectInt("servers opened after the load", Net.ServersOpened, 1);
	ExpectInts("guests the host waits for", class'CoopLink'.default.MissionSlots, Ints(1));
	Expect(class'CoopLink'.default.bCampaignWait, "the host does not wait for the guest of the load");
}
