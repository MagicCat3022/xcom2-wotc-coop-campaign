// The connection to the host closes with no word from it: its game quit without the pause menu or crashed (over direct
// IP the close comes at once). The guest's screen names the host and says that it left the campaign, and the guest
// rejoins once the host is back in the campaign. No toast repeats the screen. A guest that joined over Steam also reads that a restarted host's game needs a
// new invite: the host's Steam game server changes with its game's process (live games 2026-12-05 and 2026-12-06).
// Break: CoopLink.GuestLostHost or CoopMissionLoading say nothing of the host that left, a toast repeats the screen,
// or the Steam hint is missing.
class CoopTest_HostClosedNamesHost extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopLink'.default.bGuestSteam = false;
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped reconnecting when the host's game closed");
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "ANN LEFT");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Ann left the campaign");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You rejoin when Ann is back in the campaign.");
	ExpectStr("the toasts", Toasts(), "");
	class'CoopLink'.default.bGuestSteam = true;
	ExpectStr("the screen's hint over Steam", class'CoopMissionLoading'.static.Hint(),
		"You rejoin when Ann is back in the campaign. If Ann's game restarted, accept the new Steam invite.");
	class'CoopLink'.default.bGuestSteam = false;
}
