// Under the loading overlay (CoopLoadingScreen), which names what the player waits for, the main menu's status line
// is empty: here a host loading the Avenger after a mission, whose players rejoin after the load.
// Break: CoopStatusPanel.ShownText shows the line under the overlay.
class CoopTest_MenuStatusReconnect extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopLink'.default.bReopenAfterReturn = true;
	ExpectStr("the line without the overlay", class'CoopStatusPanel'.static.ShownText(none),
		"Co-op: the other players rejoin after loading");
	class'CoopMissionLoading'.default.bActive = true;
	ExpectStr("the line under the overlay", class'CoopStatusPanel'.static.ShownText(none), "");
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopLink'.default.bReopenAfterReturn = false;
}
