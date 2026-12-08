// The host loads a save from its pause menu on the Avenger with players 1 and 2 connected. Its server closes for the
// load with no roll call (CoopLink.HostCloseForLoad). After the load the host hosts again and waits for both guests of
// the load: the campaign goes out once, when the second is back, not to the first alone (CoopLink.AwaitLoadGuests).
// Break: the load keeps the server open, HostLoadedGame does not host again after it (live game 2026-12-06: the guest
// never got the loaded mission), or the first guest back gets the campaign alone.
class CoopTest_HostLoadWaitsForGuests extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	HostLoading(Net, Ints(1, 2));
	class'CoopLink'.static.HostCloseForLoad();
	Expect(!Net.HasServerConnection(), "the server stays open while the host loads a save");
	ExpectInt("guests counted as connected after the close", class'CoopRole'.default.ConnectedSlots.Length, 0);
	class'CoopLink'.static.HostLoadedGame("the Avenger");
	ExpectInt("servers opened after the load", Net.ServersOpened, 1);
	ExpectInts("guests the host waits for", class'CoopLink'.default.MissionSlots, Ints(1, 2));
	class'CoopRole'.default.ConnectedSlots = Ints(1);
	class'CoopLink'.static.HostGuestJoined(1);
	Expect(!class'CoopLink'.default.bCampaignSent, "the campaign went out to player 1 before player 2 was back");
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopLink'.static.HostGuestJoined(2);
	Expect(class'CoopLink'.default.bCampaignSent, "the campaign did not go out once both guests of the load were back");
}

// The host of a co-op campaign on the Avenger with its server open for direct IP and the guests Connected, about to load
// a save from its pause menu; it hosts again after a load (bAutoHostOnLoad).
static function HostLoading(CoopTestNet Net, array<int> Connected)
{
	local XComGameState Frame;

	HostBeforeHellos();
	if (!class'CoopRole'.static.CoopActive())
	{
		Frame = NewFrame();
		Frame.CreateNewStateObject(class'XComGameState_CoopCampaign');
		Submit(Frame);
	}
	class'CoopSteamJoin'.default.bStarting = false;
	class'CoopLink'.default.bAutoHostOnLoad = true;
	class'CoopLink'.default.bHostSteam = false;
	class'CoopLink'.default.HostPort = 7777;
	class'CoopLink'.default.bLoadClosed = false;
	class'CoopLink'.default.LoadSlots.Length = 0;
	class'CoopLink'.default.LoadCloseAt = 0;
	class'CoopLink'.default.LoadReopenAt = 0;
	class'CoopLink'.default.bCampaignSent = false;
	Net.bServerConnection = true;
	class'CoopLink'.default.ServerMapLoads = class'CoopLink'.default.MapLoads;    // the server opened on this map
	class'CoopRole'.default.ConnectedSlots = Connected;
}
