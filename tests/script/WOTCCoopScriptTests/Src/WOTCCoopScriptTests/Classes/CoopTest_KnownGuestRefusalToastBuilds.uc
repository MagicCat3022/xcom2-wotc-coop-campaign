// The host refuses a guest whose name it knows already (a player who joined before) and whose build of this mod
// differs: the toast at once names the guest's build, then the host's.
// Break: CoopRoster.JoinRefused leaves the comparison out of the toast for a guest whose name it knows.
class CoopTest_KnownGuestRefusalToastBuilds extends CoopScriptTest;

function Run()
{
	HostBeforeHellos();
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Host");
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.RefusedSlot = 0;
	class'CoopRoster'.static.JoinRefused(1, " -WOTCCoopCampaign build 11111111 +WOTCCoopCampaign build 22222222");
	ExpectStr("the toasts", Toasts(), "Ann's mods differ: join refused (co-op mod version 22222222, yours 11111111)");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
