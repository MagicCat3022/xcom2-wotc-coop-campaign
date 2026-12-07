// The host loads a save from its pause menu: it says so first (CoopLeaving, KIND_LOAD), then closes its server for the
// load. Its guest keeps reconnecting; its screen names the host and the load, with Stop waiting, and a toast says it.
// Break: CoopLink.GuestLostHost reads KIND_LOAD as a closed connection or ends the reconnect, or CoopMissionLoading's
// texts say nothing of the load.
class CoopTest_HostLoadGuestRejoins extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_LOAD);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped reconnecting when the host loads a save");
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "THE HOST IS LOADING A SAVE");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Ann is loading a save");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You rejoin once the save has loaded.");
	ExpectStr("the screen's button", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
	ExpectStr("the toast", Toasts(), "Ann is loading a save - you rejoin after it");
}
