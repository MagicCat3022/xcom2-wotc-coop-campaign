// A guest joins from the main menu: the host gave it player slot 1, and before the campaign came the host said that it
// loads a save (CoopLeaving, KIND_LOAD) and its connection closed. The guest has no co-op campaign yet; it keeps
// reconnecting, and its screen names the host and the load, with Stop waiting. No toast: the main menu has none to
// show, and it came up on the Avenger after the rejoin. A join the host refused stops at the close: the refusal's dialog
// says why.
// Break: CoopLink.GuestLostHost drops a join with no campaign at the close (run 20261207-191326-test_saveload-gbumepu_:
// the join screen went, and the guest sat on the main menu while the host came back), toasts the load for a first join
// (run 20261207-203247-test_first_join_host_load-7tyly0dw), or reconnects after a refusal.
class CoopTest_FirstJoinWaitsForHost extends CoopScriptTest;

function Run()
{
	Joining();
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_LOAD);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped trying when the host loaded a save during its join");
	ExpectStr("the screen's title", class'CoopMissionLoading'.static.Title(), "THE HOST IS LOADING A SAVE");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You rejoin once the save has loaded.");
	ExpectStr("the screen's button", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
	ExpectStr("toasts", Toasts(), "");

	Joining();
	class'CoopJoin'.default.bRefused = true;
	class'CoopLink'.static.GuestLostHost(1);
	Expect(!class'CoopLink'.default.bReconnecting, "the guest reconnects after the host refused its join");
	Expect(!class'CoopMissionLoading'.default.bActive, "the join screen stays after the host refused the join");
}

// A guest on the main menu whose join the host answered with player slot 1 (CoopLink.GuestJoined), no campaign yet.
static function Joining()
{
	GuestWithSlot();
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopJoin'.default.bRefused = false;
	class'CoopLeaving'.default.HostKind = 0;
	class'CoopLeaving'.default.EndedBy = "";
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopMissionLoading'.default.bActive = true;
	class'CoopMissionLoading'.default.bJoin = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.Step = class'CoopMissionLoading'.const.STEP_JOINING;
}
