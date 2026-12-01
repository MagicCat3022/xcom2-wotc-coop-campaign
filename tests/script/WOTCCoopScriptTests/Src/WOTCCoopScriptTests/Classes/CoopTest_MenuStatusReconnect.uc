// The main menu's status line names what a reconnecting guest waits for: the host's return to the Avenger, its
// mission launch, or the host leaving. Under the loading overlay, which says the same, the line is empty.
// Break: CoopMenu.StatusText gives one text for every reconnect ("the host is building a mission or loading"), or
// CoopStatusPanel.ShownText shows the line under the overlay.
class CoopTest_MenuStatusReconnect extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopLink'.default.bReconnecting = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bReturn = true;
	ExpectStr("the host's return", class'CoopStatusPanel'.static.ShownText(none),
		"Co-op: the host is returning to the Avenger. Reconnecting...");
	class'CoopMissionLoading'.default.bReturn = false;
	ExpectStr("the host's launch", class'CoopStatusPanel'.static.ShownText(none),
		"Co-op: the host is launching a mission. Reconnecting...");
	class'CoopMissionLoading'.default.bHostLeft = true;
	ExpectStr("the host leaving", class'CoopStatusPanel'.static.ShownText(none), "Co-op: the host left. Reconnecting...");
	class'CoopMissionLoading'.default.bActive = true;
	ExpectStr("the line under the overlay", class'CoopStatusPanel'.static.ShownText(none), "");
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopLink'.default.bReconnecting = false;
}
