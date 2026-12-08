// The host's first Avenger HUD on a map where its server opened: the return from a mission reopened the server on a
// timer while the game still streamed the Avenger in, and on a slow PC player 1 is back before the HUD. No save loaded
// with the server open: the server stays, no word of a load goes out, and the slots given to new players stay.
// Break: CoopLink.HostLoadedGame reads an open server with a guest at the HUD as a save loaded with it open, or HostOpen
// does not note the map it opened on (run 20261207-193255-test_missionjoin_return-pw4843pt: the guest got the
// campaign, then "the host is loading a save", and rejoined).
class CoopTest_FirstHudKeepsServer extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopTest_HostLoadWaitsForGuests'.static.HostLoading(Net, Ints(1));
	Net.bServerConnection = false;    // closed for the return from the mission
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopLink'.static.MapUnloaded();    // the mission map unloads on the way back
	class'CoopLink'.static.HostOpen(7777);    // the return's reopen (CoopLink.Tick)
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopJoin'.default.NewPlayerSlots = Ints(1);
	class'CoopLink'.static.HostLoadedGame("the Avenger");
	Expect(Net.HasServerConnection(), "the server closed at the first HUD after the return's reopen");
	Expect(class'CoopLink'.default.LoadCloseAt == 0, "a close of the server planned at the first HUD after the return's reopen");
	ExpectInt("words that the host loads a save", Net.Count("CoopLeaving"), 0);
	ExpectInt("servers opened", Net.ServersOpened, 1);
	ExpectInts("new players' slots", class'CoopJoin'.default.NewPlayerSlots, Ints(1));
}
