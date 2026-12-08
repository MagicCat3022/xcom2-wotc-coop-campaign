// A guest left the campaign itself (the credits' Back after a lost campaign) and sits on the main menu with no
// loading screen; then the host's connection closes. The guest does not reconnect: it left. A joining guest whose host
// leaves twice before the campaign comes (it loads a save twice) keeps reconnecting after the second close, from the
// "host left" screen that the first close put up.
// Break: CoopLink.GuestLostHost treats every close without a co-op campaign as a join that lost its host (run
// 20261208-170037-test_doomloss-ebsg44el: the guest reconnected from the main menu after the credits), or tells a join
// from a left campaign by CoopMissionLoading.bJoin, which the "host left" screen clears.
class CoopTest_LeftCampaignNoRejoin extends CoopScriptTest;

function Run()
{
	class'CoopTest_FirstJoinWaitsForHost'.static.Joining();
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_MENU);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(!class'CoopLink'.default.bReconnecting, "the guest reconnects to a host after it left the campaign itself");
	Expect(!class'CoopMissionLoading'.default.bActive, "a loading screen came up on the main menu after the guest left");

	class'CoopTest_FirstJoinWaitsForHost'.static.Joining();
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_LOAD);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped trying when the host loaded a save during its join");
	class'CoopLink'.default.bReconnecting = false;    // the rejoin connected and the host gave slot 1 back
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_LOAD);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped trying when the host loaded a save a second time during its join");
}
