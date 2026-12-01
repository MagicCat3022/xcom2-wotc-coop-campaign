// The host's Quit to Desktop ends the session: the host says so first (CoopLeaving, KIND_QUIT), and when the
// connection closes its guest does not reconnect and keeps the host's name for the main menu's dialog
// ("Ann ended the session.").
// Break: CoopLink.GuestLostHost reconnects after the host quit (it ignores CoopLeaving.TakeHostKind), or
// CoopLeaving.HostQuit keeps no name.
class CoopTest_HostQuitEndsSession extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopTest_HostMenuKeepsReconnect'.static.HostSays(class'CoopLeaving'.const.KIND_QUIT);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(!class'CoopLink'.default.bReconnecting, "the guest reconnects to a host that quit");
	Expect(!class'CoopMissionLoading'.default.bActive, "the guest's screen waits for a host that quit");
	ExpectStr("who ended the session", class'CoopLeaving'.default.EndedBy, "Ann");
}
